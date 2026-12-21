# frozen_string_literal: true

require_relative "../../script/lib/live_check_issue"

RSpec.describe LiveCheckIssue do
  let(:calls) { [] }
  let(:open_issues) { [] }
  let(:runner) do
    lambda do |*args|
      calls << args
      (args.first(2) == %w[issue list]) ? JSON.generate(open_issues) : ""
    end
  end

  def sync(failed, runner: self.runner)
    described_class.sync(failed: failed, report: "report", run_url: "https://run/1", runner: runner)
  end

  def marker(*names) = "<!-- live-check: #{names.sort.join(",")} -->"

  it "opens one labelled issue on the first failure" do
    expect(sync(["skater/summary"])).to eq(:opened)
    create = calls.find { |c| c.first(2) == %w[issue create] }
    expect(create).to include("--label", "live-check")
    expect(create.last).to include("report", "https://run/1")
  end

  it "comments on the open issue instead of opening a second when the failures change" do
    open_issues << {"number" => 7, "body" => "x #{marker("a")}", "comments" => []}
    expect(sync(%w[a b])).to eq(:commented)
    expect(calls.map { |c| c.first(2) }).not_to include(%w[issue create])
    expect(calls).to include(satisfy { |c| c.first(3) == %w[issue comment 7] })
  end

  it "stays quiet when the failing endpoints are the same as in the issue" do
    open_issues << {"number" => 7, "body" => "x #{marker("a", "b")}", "comments" => []}
    expect(sync(%w[b a])).to eq(:unchanged)
    expect(calls.size).to eq(1) # only the list
  end

  it "compares against the latest comment, not the first body" do
    open_issues << {"number" => 7, "body" => marker("a"), "comments" => [{"body" => marker("a", "b")}]}
    expect(sync(%w[a b])).to eq(:unchanged)
    expect(sync(["a"])).to eq(:commented)
  end

  it "uses the lowest-numbered issue when several are open" do
    open_issues.push({"number" => 9, "body" => "", "comments" => []}, {"number" => 7, "body" => "", "comments" => []})
    sync(["a"])
    expect(calls).to include(satisfy { |c| c.first(3) == %w[issue comment 7] })
  end

  it "comments and closes the issue when a run passes" do
    open_issues << {"number" => 7, "body" => marker("a"), "comments" => []}
    expect(sync([])).to eq(:closed)
    expect(calls.map { |c| c.first(3) }).to include(%w[issue comment 7], %w[issue close 7])
  end

  it "does nothing when a run passes and no issue is open" do
    expect(sync([])).to eq(:none)
    expect(calls.size).to eq(1)
  end
end
