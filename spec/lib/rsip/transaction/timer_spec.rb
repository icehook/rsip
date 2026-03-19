require "spec_helper"

describe RSIP::Transaction::Timers do
  describe "base timer constants" do
    it "T1 is 500 ms" do
      expect(RSIP::Transaction::Timers::T1).to eq(500)
    end

    it "T2 is 4000 ms" do
      expect(RSIP::Transaction::Timers::T2).to eq(4000)
    end

    it "T4 is 5000 ms" do
      expect(RSIP::Transaction::Timers::T4).to eq(5000)
    end
  end

  describe "derived timer constants" do
    it "TIMER_B is 64 * T1 = 32000 ms" do
      expect(RSIP::Transaction::Timers::TIMER_B).to eq(32_000)
    end

    it "TIMER_A equals T1" do
      expect(RSIP::Transaction::Timers::TIMER_A).to eq(RSIP::Transaction::Timers::T1)
    end

    it "TIMER_C is 180000 ms (3 minutes)" do
      expect(RSIP::Transaction::Timers::TIMER_C).to eq(180_000)
    end

    it "TIMER_D is 32000 ms" do
      expect(RSIP::Transaction::Timers::TIMER_D).to eq(32_000)
    end

    it "TIMER_E equals T1" do
      expect(RSIP::Transaction::Timers::TIMER_E).to eq(RSIP::Transaction::Timers::T1)
    end

    it "TIMER_F is 64 * T1" do
      expect(RSIP::Transaction::Timers::TIMER_F).to eq(64 * RSIP::Transaction::Timers::T1)
    end

    it "TIMER_G equals T1" do
      expect(RSIP::Transaction::Timers::TIMER_G).to eq(RSIP::Transaction::Timers::T1)
    end

    it "TIMER_H is 64 * T1" do
      expect(RSIP::Transaction::Timers::TIMER_H).to eq(64 * RSIP::Transaction::Timers::T1)
    end

    it "TIMER_I equals T4" do
      expect(RSIP::Transaction::Timers::TIMER_I).to eq(RSIP::Transaction::Timers::T4)
    end

    it "TIMER_J is 64 * T1" do
      expect(RSIP::Transaction::Timers::TIMER_J).to eq(64 * RSIP::Transaction::Timers::T1)
    end

    it "TIMER_K equals T4" do
      expect(RSIP::Transaction::Timers::TIMER_K).to eq(RSIP::Transaction::Timers::T4)
    end
  end
end

describe RSIP::Transaction::Timer do
  describe ".new" do
    it "creates a timer with the given name and interval_ms" do
      timer = RSIP::Transaction::Timer.new(name: :timer_a, interval_ms: 500)
      expect(timer.name).to eq(:timer_a)
      expect(timer.interval_ms).to eq(500)
    end

    it "defaults fired to false" do
      timer = RSIP::Transaction::Timer.new(name: :timer_b, interval_ms: 32_000)
      expect(timer.fired).to eq(false)
    end
  end

  describe "#fired?" do
    it "returns false initially" do
      timer = RSIP::Transaction::Timer.new(name: :timer_a, interval_ms: 500)
      expect(timer.fired?).to eq(false)
    end

    it "returns true after setting fired = true" do
      timer = RSIP::Transaction::Timer.new(name: :timer_a, interval_ms: 500)
      timer.fired = true
      expect(timer.fired?).to eq(true)
    end
  end

  describe "#==" do
    it "is equal to another timer with the same name" do
      t1 = RSIP::Transaction::Timer.new(name: :timer_a, interval_ms: 500)
      t2 = RSIP::Transaction::Timer.new(name: :timer_a, interval_ms: 1000)
      expect(t1).to eq(t2)
    end

    it "is not equal to a timer with a different name" do
      t1 = RSIP::Transaction::Timer.new(name: :timer_a, interval_ms: 500)
      t2 = RSIP::Transaction::Timer.new(name: :timer_b, interval_ms: 500)
      expect(t1).not_to eq(t2)
    end
  end
end
