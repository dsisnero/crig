require "../../completion/options/merge"
require "../../completion/options/unsupported_option"
require "../../catalog/catalog"
require "./wire/dialects"

module Crig::Providers::OpenAI
  # The refusals OpenAI's catalog entry for a body's model makes of the final
  # body (pinned `providers/openai/options.rs::check_body`): while the model
  # reasons, one whose sampling rule is `reasoning_off` takes no `temperature`,
  # `top_p` or `top_logprobs` (nor, on Chat Completions, `logprobs`), and one
  # that needs reasoning off for tools cannot take tools on Chat Completions at
  # all. These are fields `additional_params` can set, so the check reads the
  # final body, and the request's policy decides what a refusal does.
  module OptionsCheck
    alias Refusal = Crig::Completion::Options::Merge::CatalogRefusal

    # The endpoint a body is for: the two reads differ in the effort pointer and
    # in the fields Chat Completions carries.
    enum Endpoint
      ChatCompletions
      Responses
    end

    # `body` after the refusals above, reported through `wire`'s request policy.
    def self.check_body(
      wire : Crig::Completion::Options::Mapper,
      request : Crig::Completion::Request::CompletionRequest,
      body : Hash(String, JSON::Any),
      endpoint : Endpoint,
    ) : Hash(String, JSON::Any)
      Crig::Completion::Options::Merge.catalog_refusals(wire, request, body, refusals(body, endpoint))
    end

    # The parts of `body` OpenAI's catalog entry refuses on `endpoint`.
    def self.refusals(body : Hash(String, JSON::Any), endpoint : Endpoint) : Array(Refusal)
      refusals = [] of Refusal
      model = body["model"]?.try(&.as_s?) || return refusals
      spec = Crig::Catalog::Catalog.lookup(Crig::Providers::OpenAI::Wire::Dialects::OPENAI.name, model) || return refusals

      effort, effort_field = effort_of(body, endpoint)
      # The model reasons unless the body sets effort `none`; with no effort it
      # reasons when the catalog names its default level.
      level = effort.try(&.as_s?)
      reasons = level.nil? ? !spec.reasoning.default.nil? : level != "none"
      sampling_refusals(refusals, spec, body, endpoint, effort_field) if reasons
      tools_refusal(refusals, spec, body, endpoint)
      refusals
    end

    # The effort the body states, and the field's own name for a fix's advice.
    private def self.effort_of(body : Hash(String, JSON::Any), endpoint : Endpoint) : {JSON::Any?, String}
      case endpoint
      in .chat_completions? then {body["reasoning_effort"]?, "reasoning_effort"}
      in .responses?        then {reasoning_effort(body), "reasoning.effort"}
      end
    end

    # A sampling field the model refuses while it reasons, per field the body
    # carries: the fix names the effort field, and suggests `none` only where the
    # model can turn reasoning off.
    private def self.sampling_refusals(
      refusals : Array(Refusal),
      spec : Crig::Catalog::ModelSpec,
      body : Hash(String, JSON::Any),
      endpoint : Endpoint,
      effort_field : String,
    ) : Nil
      return unless spec.sampling.try(&.reasoning_off?)

      sampling = case endpoint
                 in .chat_completions? then %w[temperature top_p top_logprobs logprobs]
                 in .responses?        then %w[temperature top_p top_logprobs]
                 end
      sampling.each do |field|
        value = body[field]?
        next if value.nil? || value.raw.nil?

        fix = if spec.reasoning.can_disable?
                "remove `#{field}` or set `#{effort_field}` to `none`"
              else
                "remove `#{field}`"
              end
        refusals << Refusal.new(
          field,
          "the model rejects `#{field}` while it reasons, which it does unless " \
          "`#{effort_field}` is `none`; #{fix}",
        )
      end
    end

    # The Chat Completions tool rule: a model that needs reasoning off for tools
    # and cannot turn it off refuses the request's tools on that endpoint only.
    private def self.tools_refusal(
      refusals : Array(Refusal),
      spec : Crig::Catalog::ModelSpec,
      body : Hash(String, JSON::Any),
      endpoint : Endpoint,
    ) : Nil
      return unless endpoint.chat_completions?
      return if !spec.compat.chat_tools_need_reasoning_off? || spec.reasoning.can_disable?

      tools = body["tools"]?.try(&.as_a?)
      return if tools.nil? || tools.empty?

      refusals << Refusal.new(
        "tools",
        "the model cannot call tools through Chat Completions; use the Responses API",
      )
    end

    # The Responses body's `reasoning.effort`.
    private def self.reasoning_effort(body : Hash(String, JSON::Any)) : JSON::Any?
      body["reasoning"]?.try(&.as_h?).try(&.["effort"]?)
    end
  end
end
