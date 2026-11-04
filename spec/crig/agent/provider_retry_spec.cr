require "../../spec_helper"

# A completion model that raises a retryable (or final) provider failure for
# its first `@failures` calls, then succeeds — used to assert that a run
# re-issues a transient provider failure before failing.
class TransientThenSuccessModel
  include Crig::Completion::CompletionModel

  getter calls = 0

  def initialize(@failures : Int32, @retryable : Bool = true, @unified : Bool = false)
  end

  def completion(request : Crig::Completion::Request::CompletionRequest)
    @calls += 1
    raise transient_error if @calls <= @failures

    Crig::Completion::CompletionResponse(String).new(
      Crig::OneOrMany(Crig::Completion::AssistantContent).one(Crig::Completion::AssistantContent.text("ok")),
      Crig::Completion::Usage.new,
      "raw",
    )
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    [Crig::StreamingCompletionResponse(String).new]
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end

  # A wire-driven model fails with the unified error and a legacy adapter with
  # the stand-in family; the run reads the verdict from either.
  private def transient_error : Exception
    if @unified
      return Crig::ProviderError.from_http_response(
        @retryable ? 503 : 400,
        "transient provider failure",
      )
    end

    response = Crig::ProviderResponseError.without_status("transient provider failure")
    response = @retryable ? response.with_transient(true) : response.with_refusal(true)
    Crig::Completion::CompletionError.new(
      "ProviderResponseError: transient provider failure",
      Crig::Completion::CompletionError::Kind::ProviderResponse,
      provider_response: response,
    )
  end
end

module Crig
  describe "provider retry inside a run (upstream #2500)" do
    it "re-issues a retryable provider failure until it succeeds" do
      model = TransientThenSuccessModel.new(2)

      response = AgentRunner(typeof(model)).new(model)
        .max_turns(1)
        .run(Completion::Message.user("answer"))

      response.output.should eq("ok")
      model.calls.should eq(3)
    end

    it "does not spend a turn on a retried attempt" do
      model = TransientThenSuccessModel.new(1)

      response = AgentRunner(typeof(model)).new(model)
        .max_turns(1)
        .run(Completion::Message.user("answer"))

      response.output.should eq("ok")
      response.completion_calls.size.should eq(1)
    end

    it "respects a configured retry budget and surfaces the failure" do
      model = TransientThenSuccessModel.new(10)

      expect_raises(Completion::CompletionError, /transient provider failure/) do
        AgentRunner(typeof(model)).new(model)
          .max_turns(1)
          .provider_retries(1)
          .run(Completion::Message.user("answer"))
      end

      model.calls.should eq(2) # initial attempt + 1 retry
    end

    it "gives up after the default retry budget" do
      model = TransientThenSuccessModel.new(10)

      expect_raises(Completion::CompletionError, /transient provider failure/) do
        AgentRunner(typeof(model)).new(model)
          .max_turns(1)
          .run(Completion::Message.user("answer"))
      end

      model.calls.should eq(4) # initial attempt + 3 retries
    end

    it "re-issues a retryable failure raised as the unified provider error" do
      model = TransientThenSuccessModel.new(2, unified: true)

      response = AgentRunner(typeof(model)).new(model)
        .max_turns(1)
        .run(Completion::Message.user("answer"))

      response.output.should eq("ok")
      model.calls.should eq(3)
    end

    it "does not retry a non-retryable unified provider error" do
      model = TransientThenSuccessModel.new(10, retryable: false, unified: true)

      expect_raises(Crig::ProviderError, /transient provider failure/) do
        AgentRunner(typeof(model)).new(model)
          .max_turns(1)
          .run(Completion::Message.user("answer"))
      end

      model.calls.should eq(1)
    end

    it "does not retry a non-retryable provider failure" do
      model = TransientThenSuccessModel.new(10, retryable: false)

      expect_raises(Completion::CompletionError) do
        AgentRunner(typeof(model)).new(model)
          .max_turns(1)
          .run(Completion::Message.user("answer"))
      end

      model.calls.should eq(1)
    end
  end
end
