require "spec_helper"

describe RSIP::Publication do
  describe "#publish" do
    # RFC 3903 Section 4.2: an initial PUBLISH MUST NOT contain a SIP-If-Match
    # header field and MUST contain a body with the published event state.
    it "emits an initial publish without an entity-tag" do
      publication = described_class.new(event: "presence", expires: 3600)
      result = publication.publish("<presence/>")

      expect(result.state).to eq(:publishing)
      action = result.actions.first
      expect(action[:type]).to eq(:send_publish)
      expect(action[:event]).to eq("presence")
      expect(action[:sip_if_match]).to be_nil
      expect(action[:expires]).to eq(3600)
      expect(action[:body]).to eq("<presence/>")
    end

    it "rejects an initial publish without a body" do
      publication = described_class.new(event: "presence")

      expect { publication.publish("") }.to raise_error(ArgumentError)
    end
  end

  describe "publication lifecycle" do
    def published(etag: "tag-1")
      publication = described_class.new(event: "presence", expires: 3600)
      publication.publish("<presence/>")
      publication.receive_response(status: 200, etag: etag)
      publication
    end

    # RFC 3903 Section 4.3: a refresh MUST carry SIP-If-Match with the stored
    # entity-tag and MUST NOT have a body.
    it "refreshes with the entity-tag and no body" do
      action = published.refresh.actions.first

      expect(action[:sip_if_match]).to eq("tag-1")
      expect(action[:body]).to be_nil
      expect(action[:expires]).to eq(3600)
    end

    # RFC 3903 Section 4.4: a modify MUST carry SIP-If-Match and MUST contain a body.
    it "modifies with the entity-tag and the new body" do
      action = published.modify("<presence><note/></presence>").actions.first

      expect(action[:sip_if_match]).to eq("tag-1")
      expect(action[:body]).to eq("<presence><note/></presence>")
    end

    # RFC 3903 Section 4.5: removal sets Expires to 0, carries SIP-If-Match, and
    # MUST NOT contain a body.
    it "removes with Expires 0 and no body" do
      action = published.remove.actions.first

      expect(action[:sip_if_match]).to eq("tag-1")
      expect(action[:expires]).to eq(0)
      expect(action[:body]).to be_nil
    end

    # RFC 3903 Section 4.3: the 2xx response carries a SIP-ETag that the EPA MUST
    # store, replacing any existing entity-tag for the event state.
    it "stores the entity-tag from the 2xx response, replacing the old one" do
      publication = published(etag: "tag-1")
      publication.refresh
      result = publication.receive_response(status: 200, etag: "tag-2")

      expect(result.etag).to eq("tag-2")
      expect(publication.etag).to eq("tag-2")
    end

    # RFC 3903 Section 5: on 412 the EPA MUST discard the entity-tag and SHOULD
    # publish event state again as an initial publication.
    it "discards the entity-tag on 412 and recommends an initial publication" do
      publication = published
      publication.refresh
      result = publication.receive_response(status: 412)

      expect(publication.etag).to be_nil
      expect(result.state).to eq(:initial)
      expect(result.actions.map { |action| action[:type] }).to eq([:initial_publication])
    end

    # RFC 3903 leaves a refused PUBLISH to the caller. Returning to a state the
    # caller can act from keeps a retry possible instead of stranding the object
    # in :publishing.
    it "returns to :initial when an initial publish is refused" do
      publication = described_class.new(event: "presence")
      publication.publish("<presence/>")
      result = publication.receive_response(status: 500)

      expect(result.state).to eq(:initial)
      expect(publication.publish("<presence/>").actions.size).to eq(1)
    end

    it "returns to :published when a refresh is refused, keeping the entity-tag" do
      publication = published
      publication.refresh
      result = publication.receive_response(status: 500)

      expect(result.state).to eq(:published)
      expect(result.etag).to eq("tag-1")
      expect(publication.refresh.actions.first[:sip_if_match]).to eq("tag-1")
    end

    it "clears the pending removal when the removal is refused" do
      publication = published
      publication.remove
      refused = publication.receive_response(status: 403)

      expect(refused.state).to eq(:published)

      publication.refresh
      accepted = publication.receive_response(status: 200, etag: "tag-2")

      expect(accepted.state).to eq(:published)
      expect(accepted.etag).to eq("tag-2")
    end

    # RFC 3903 Section 4.3: a 2xx PUBLISH response carries the SIP-ETag. Without
    # one there is nothing to refresh, so the object stays unpublished.
    it "stays unpublished when a 2xx carries no SIP-ETag for an initial publish" do
      publication = described_class.new(event: "presence")
      publication.publish("<presence/>")
      result = publication.receive_response(status: 200)

      expect(result.state).to eq(:initial)
      expect(publication.etag).to be_nil
      expect(publication.refresh.actions).to be_empty
    end

    # RFC 3903 Section 4.3: the ESC returns the same SIP-ETag for the same event
    # state, so a refresh response that omits it leaves the stored one in place.
    it "keeps the stored entity-tag when a refresh response omits SIP-ETag" do
      publication = published
      publication.refresh
      result = publication.receive_response(status: 200, etag: nil)

      expect(result.state).to eq(:published)
      expect(result.etag).to eq("tag-1")
    end

    # RFC 3903 Section 4.5: once the ESC accepts a removal there is no event state
    # left, so the entity-tag is gone with it.
    it "ends in the removed state after a 2xx to a removal" do
      publication = published
      publication.remove
      result = publication.receive_response(status: 200)

      expect(result.state).to eq(:removed)
      expect(publication.etag).to be_nil
    end
  end

  describe "serialization" do
    # AGENTS.md: every stateful object exports its full state with String keys and
    # rebuilds from the same Hash shape.
    it "round-trips through to_h and from_h" do
      publication = described_class.new(event: "presence", expires: 3600)
      publication.publish("<presence/>")
      publication.receive_response(status: 200, etag: "tag-1")

      restored = described_class.from_h(publication.to_h)

      expect(restored.state).to eq(:published)
      expect(restored.event).to eq("presence")
      expect(restored.expires).to eq(3600)
      expect(restored.etag).to eq("tag-1")
    end

    # AGENTS.md: the exported Hash carries the full state. RFC 3903 Section 4.5:
    # a removal awaiting its response must still end in :removed after a round
    # trip, not fall back to a published state.
    it "keeps a pending removal across to_h and from_h" do
      publication = described_class.new(event: "presence", expires: 3600)
      publication.publish("<presence/>")
      publication.receive_response(status: 200, etag: "tag-1")
      publication.remove

      restored = described_class.from_h(publication.to_h)
      result = restored.receive_response(status: 200)

      expect(result.state).to eq(:removed)
      expect(restored.etag).to be_nil
    end

    it "rejects a payload whose state is not one the machine enters" do
      hash = described_class.new(event: "presence").to_h

      expect { described_class.from_h(hash.merge("state" => "bogus")) }
        .to raise_error(ArgumentError, /unknown publication state/)
    end

    it "rejects a payload with no state" do
      hash = described_class.new(event: "presence").to_h

      expect { described_class.from_h(hash.reject { |key, _| key == "state" }) }
        .to raise_error(ArgumentError, /unknown publication state/)
    end
  end
end
