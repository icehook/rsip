require "spec_helper"

include RSIP::Message

describe RSIP::Message::CancelHelper do
  let(:invite) { Message.parse(INVITE) }
  let(:cancel) { CancelHelper.build_cancel(invite) }

  describe ".build_cancel" do
    it "returns a SIPRequest" do
      cancel.should be_an_instance_of(SIPRequest)
    end

    it "has method CANCEL" do
      cancel.method.should == "CANCEL"
    end

    it "has the same Call-ID as the original INVITE" do
      cancel.call_id.should == invite.call_id
    end

    it "has the same From value as the original INVITE" do
      cancel_from = cancel.headers_by_key("from").first
      invite_from = invite.headers_by_key("from").first
      cancel_from.value.should == invite_from.value
    end

    it "has the same To value as the original INVITE" do
      cancel_to = cancel.headers_by_key("to").first
      invite_to = invite.headers_by_key("to").first
      cancel_to.value.should == invite_to.value
    end

    it "has a CSeq with the same sequence number but CANCEL method" do
      cseq = cancel.headers_by_key("cseq").first
      cseq.value.should == "1 CANCEL"
    end

    it "has the same top Via branch as the original INVITE" do
      cancel_via = cancel.headers_by_key("via").first
        cancel_branch = cancel_via.value.to_s.match(/;branch=([^;,\s]+)/)&.captures&.first
        invite_first_via = invite.headers_by_key("via").first.value.to_s.split(",").first.to_s
        invite_branch = invite_first_via.match(/;branch=([^;,\s]+)/)&.captures&.first
      cancel_branch.should == invite_branch
    end
  end

  describe ".matches_invite?" do
    it "returns true for a CANCEL built from the INVITE" do
      CancelHelper.matches_invite?(cancel, invite).should == true
    end

    it "returns false when Call-ID differs" do
      other_invite = Message.parse(INVITE_WITH_COMPACT_HEADERS)
      other_cancel = CancelHelper.build_cancel(other_invite)
      CancelHelper.matches_invite?(other_cancel, invite).should == false
    end
  end
end
