require "securerandom"
require "rsip/message/message_helper"

module RSIP
  class Agent
    # @return [StandardError, nil] most recent send error captured by the agent
    attr_reader :last_message_error

    # Queue a SIP MESSAGE for delivery.
    #
    # This method is thread-safe and non-blocking. The actual send work happens
    # in the agent run-loop thread. On success/failure it emits :message_sent or
    # :message_failed callbacks.
    #
    # @param to [String] target SIP URI (for example, "sip:bob@example.com")
    # @param body [String] MESSAGE body
    # @param content_type [String] MIME type for MESSAGE body
    # @return [String] generated message identifier
    def send_message(to, body, content_type: "text/plain")
      message_id = next_message_id

      command = {
        :type => :send_message,
        :id => message_id,
        :to => to,
        :body => body,
        :content_type => content_type
      }

      @state_mutex.synchronize do
        @command_queue << command
        @state_cv.broadcast
      end

      message_id
    end

    private

    def initialize_message_state
      @message_seq = 0
      @command_queue = []
      @last_message_error = nil
      @transport_sender = default_transport_sender
    end

    def set_transport_sender(sender)
      @transport_sender = sender
    end

    def drain_commands
      commands = @state_mutex.synchronize do
        queued = @command_queue.dup
        @command_queue.clear
        queued
      end

      commands.each do |command|
        case command[:type]
        when :send_message
          process_send_message(command)
        end
      end
    end

    def next_message_id
      @state_mutex.synchronize do
        @message_seq += 1
        "msg-#{@message_seq}-#{SecureRandom.hex(4)}"
      end
    end

    def process_send_message(command)
      request = build_message_request(command)
      emit(:message, request)

      begin
        @transport_sender.call(request)
        emit(:message_sent, :id => command[:id], :to => command[:to])
      rescue StandardError => e
        @last_message_error = e
        emit(:message_failed, :id => command[:id], :to => command[:to], :error => e.message)
      end
    end

    def build_message_request(command)
      from = configuration_from_aor

      RSIP::Message::MessageHelper.build_message(
        command[:to],
        :body => command[:body].to_s,
        :from => from,
        :to => "<#{command[:to]}>",
        :call_id => command[:id],
        :cseq => next_cseq,
        :content_type => command[:content_type]
      )
    end

    def configuration_from_aor
      if @configuration && @configuration.respond_to?(:sip) && @configuration.sip.respond_to?(:aor)
        "<#{@configuration.sip.aor}>"
      else
        "<sip:agent@localhost>"
      end
    end

    def next_cseq
      @state_mutex.synchronize do
        @cseq ||= 1
        current = @cseq
        @cseq += 1
        current
      end
    end

    def default_transport_sender
      lambda { |_request| true }
    end
  end
end
