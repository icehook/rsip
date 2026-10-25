require "spec_helper"
require "rsip/auth/identity/canonicalizer"

describe RSIP::Auth::Identity::Canonicalizer do
  describe ".call" do
    it "orders top-level keys lexicographically" do
      input = { "z" => 1, "a" => 2, "m" => 3 }

      expect(described_class.call(input)).to eq('{"a":2,"m":3,"z":1}')
    end

    it "orders nested hashes recursively" do
      input = {
        "outer" => { "z" => { "b" => 2, "a" => 1 }, "a" => 0 },
        "first" => true
      }

      expect(described_class.call(input)).to eq(
        '{"first":true,"outer":{"a":0,"z":{"a":1,"b":2}}}'
      )
    end

    it "preserves array element order" do
      input = { "values" => [{ "b" => 2, "a" => 1 }, "second", 3] }

      expect(described_class.call(input)).to eq(
        '{"values":[{"a":1,"b":2},"second",3]}'
      )
    end

    it "escapes quotes, backslashes, and control characters" do
      input = { "value" => "quote \" slash \\ controls\b\f\n\r\t\u0001" }

      expect(described_class.call(input)).to eq(
        '{"value":"quote \" slash \\\\ controls\\b\\f\\n\\r\\t\\u0001"}'
      )
    end

    it "serializes integer values" do
      expect(described_class.call("value" => -42)).to eq('{"value":-42}')
    end

    it "serializes boolean and null values" do
      input = { "enabled" => true, "disabled" => false, "missing" => nil }

      expect(described_class.call(input)).to eq(
        '{"disabled":false,"enabled":true,"missing":null}'
      )
    end

    it "rejects a non-Hash input" do
      expect { described_class.call(["not", "a", "hash"]) }.to raise_error(ArgumentError)
    end

    it "rejects unsupported value types" do
      expect { described_class.call("value" => Object.new) }.to raise_error(ArgumentError)
    end
  end
end
