# frozen_string_literal: true

require "json"
require "open3"

# Keeps one open +live-check+ issue in step with the live check (#145): opens it on the first
# failure, comments only when the set of failing endpoints changes, and closes it when a run passes.
module LiveCheckIssue
  LABEL = "live-check"
  TITLE = "NHL live check failing"

  # Runs +gh+ and returns its output.
  #
  # @param args [Array<String>] arguments after +gh+
  # @return [String] stdout
  # @raise [RuntimeError] if +gh+ fails
  def self.gh(*args)
    out, err, status = Open3.capture3("gh", *args)
    raise "gh #{args.first(2).join(" ")} failed: #{err}" unless status.success?

    out
  end

  # @param failed [Array<String>] names of the failing endpoints, empty when the run passed
  # @param report [String] the Markdown report
  # @param run_url [String] link to this run
  # @param runner [#call] takes +gh+ arguments, returns stdout; swapped for a stub in specs
  # @return [Symbol] +:opened+, +:commented+, +:unchanged+, +:closed+ or +:none+
  def self.sync(failed:, report:, run_url:, runner: method(:gh))
    open_issues = JSON.parse(runner.call("issue", "list", "--label", LABEL, "--state", "open",
      "--json", "number,body,comments"))
    issue = open_issues.min_by { |i| i["number"] }
    marker = "<!-- live-check: #{failed.sort.join(",")} -->"
    body = "#{report}\n\n[Run](#{run_url})\n#{marker}"

    if failed.empty?
      return :none unless issue

      runner.call("issue", "comment", issue["number"].to_s, "--body", "Recovered: every endpoint passed in [this run](#{run_url}).")
      runner.call("issue", "close", issue["number"].to_s)
      :closed
    elsif issue.nil?
      runner.call("label", "create", LABEL, "--description", "The daily NHL live check failed", "--color", "B60205", "--force")
      runner.call("issue", "create", "--label", LABEL, "--title", TITLE, "--body", body)
      :opened
    elsif (issue["comments"].to_a.last || issue)["body"].to_s.include?(marker)
      :unchanged
    else
      runner.call("issue", "comment", issue["number"].to_s, "--body", body)
      :commented
    end
  end
end
