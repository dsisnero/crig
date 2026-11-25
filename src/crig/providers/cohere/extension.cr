require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../cohere"

module Crig
  module Providers
    module Cohere
      # Cohere's typed request options and reply extras (upstream
      # `providers/cohere/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # The shared section goes to both of Cohere's routes, the Compatibility API
      # and the native chat API; the `"cohere.chat"` section goes to the native
      # API only, because that is the API the port's chat wire states. The extras
      # read the fields a native reply carries beyond the normalized answer.
      #
      # `BilledUnits` and `Tokens` are stated **here** rather than reused from
      # the family: upstream scopes its extras' copies to this module, and the
      # family's `Crig::Providers::Cohere::BilledUnits` name is shared by the
      # embedding reply's type and the legacy chat reply's, so naming them at
      # family level would read one type where the other was meant.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Cohere's wires report.
        PROVIDER = Crig::Providers::Cohere::PROVIDER_NAME
        # The request options.
        alias Options = CohereOptions
        # The typed view of a reply.
        alias Extras = CohereExtras

        # The units Cohere bills a request by.
        struct BilledUnits
          include JSON::Serializable

          # `input_tokens`.
          @[JSON::Field(key: "input_tokens")]
          getter input_tokens : Float64? = nil
          # `output_tokens`.
          @[JSON::Field(key: "output_tokens")]
          getter output_tokens : Float64? = nil
          # `search_units`.
          @[JSON::Field(key: "search_units")]
          getter search_units : Float64? = nil
          # `classifications`.
          getter classifications : Float64? = nil

          def initialize(
            @input_tokens : Float64? = nil,
            @output_tokens : Float64? = nil,
            @search_units : Float64? = nil,
            @classifications : Float64? = nil,
          )
          end
        end

        # The tokens a request read and wrote, system overhead included.
        struct Tokens
          include JSON::Serializable

          # `input_tokens`.
          @[JSON::Field(key: "input_tokens")]
          getter input_tokens : Float64? = nil
          # `output_tokens`.
          @[JSON::Field(key: "output_tokens")]
          getter output_tokens : Float64? = nil

          def initialize(@input_tokens : Float64? = nil, @output_tokens : Float64? = nil)
          end
        end

        # The log probabilities of one stretch of generated text.
        struct Logprob
          include JSON::Serializable

          # `token_ids`.
          @[JSON::Field(key: "token_ids")]
          getter token_ids : Array(Int64) = [] of Int64
          # `text`, the tokens decoded.
          getter text : String? = nil
          # `logprobs`, one per token.
          getter logprobs : Array(Float64) = [] of Float64

          def initialize(
            @token_ids : Array(Int64) = [] of Int64,
            @text : String? = nil,
            @logprobs : Array(Float64) = [] of Float64,
          )
          end
        end
      end

      # How the native API cites the documents a reply uses.
      enum CitationMode
        # `ENABLED`.
        Enabled
        # `DISABLED`.
        Disabled
        # `FAST`.
        Fast
        # `ACCURATE`.
        Accurate
        # `OFF`.
        Off

        # The word the native API reads.
        def to_wire : String
          case self
          in .enabled?  then "ENABLED"
          in .disabled? then "DISABLED"
          in .fast?     then "FAST"
          in .accurate? then "ACCURATE"
          in .off?      then "OFF"
          end
        end
      end

      # The safety instruction the native API adds to the prompt.
      enum SafetyMode
        # `CONTEXTUAL`, the default.
        Contextual
        # `STRICT`.
        Strict
        # `OFF`.
        Off

        # The word the native API reads.
        def to_wire : String
          case self
          in .contextual? then "CONTEXTUAL"
          in .strict?     then "STRICT"
          in .off?        then "OFF"
          end
        end
      end

      # Cohere's request options.
      struct CohereOptions
        include Crig::Completion::Options::ExtensionOptions

        # The fields both routes read.
        getter shared : CohereShared
        # The fields only the native chat API reads.
        getter chat : CohereNative

        def initialize(
          @shared : CohereShared = CohereShared.new,
          @chat : CohereNative = CohereNative.new,
        )
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # Each route's section, by the API its wire states. An empty one is
        # dropped by `ProviderOptions#set`.
        def sections : Hash(String, JSON::Any)
          {
            Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value,
            "cohere.chat"                                      => @chat.to_json_value,
          }
        end

        # Penalize tokens by how often they appeared (`frequency_penalty`, 0.0 to
        # 1.0).
        def frequency_penalty(penalty : Float64) : self
          self.class.new(@shared.frequency_penalty(penalty), @chat)
        end

        # Penalize tokens that appeared at all (`presence_penalty`, 0.0 to 1.0).
        def presence_penalty(penalty : Float64) : self
          self.class.new(@shared.presence_penalty(penalty), @chat)
        end

        # How the native API cites the documents (`citation_options.mode`).
        def citation_mode(mode : CitationMode) : self
          self.class.new(@shared, @chat.citation_mode(mode))
        end

        # The safety instruction the native API adds (`safety_mode`).
        def safety_mode(mode : SafetyMode) : self
          self.class.new(@shared, @chat.safety_mode(mode))
        end

        # The request's queue priority on the native API (`priority`): lower is
        # served first, and 0 is the default.
        def priority(priority : Int64) : self
          self.class.new(@shared, @chat.priority(priority))
        end

        # Sample from the `top_k` most likely tokens on the native API (`k`).
        def top_k(top_k : Int64) : self
          self.class.new(@shared, @chat.top_k(top_k))
        end

        # Return each generated token's log probability on the native API
        # (`logprobs`), read back as `CohereExtras#logprobs`.
        def logprobs(logprobs : Bool) : self
          self.class.new(@shared, @chat.logprobs(logprobs))
        end
      end

      # The fields both Cohere routes read.
      struct CohereShared
        # `frequency_penalty`.
        getter frequency_penalty : Float64?
        # `presence_penalty`.
        getter presence_penalty : Float64?

        def initialize(@frequency_penalty : Float64? = nil, @presence_penalty : Float64? = nil)
        end

        # `frequency_penalty`.
        def frequency_penalty(penalty : Float64) : self
          self.class.new(penalty, @presence_penalty)
        end

        # `presence_penalty`.
        def presence_penalty(penalty : Float64) : self
          self.class.new(@frequency_penalty, penalty)
        end

        # The object the section carries, with the unset fields left out.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          unless @frequency_penalty.nil?
            fields["frequency_penalty"] = JSON::Any.new(@frequency_penalty)
          end
          unless @presence_penalty.nil?
            fields["presence_penalty"] = JSON::Any.new(@presence_penalty)
          end
          JSON::Any.new(fields)
        end
      end

      # The fields only the native chat API reads.
      struct CohereNative
        # `citation_options.mode`.
        getter citation_mode : CitationMode?
        # `safety_mode`.
        getter safety_mode : SafetyMode?
        # `priority`.
        getter priority : Int64?
        # `k`: the number of most likely tokens to sample from.
        getter top_k : Int64?
        # `logprobs`: whether each token's log probability comes back.
        getter logprobs : Bool?

        def initialize(
          @citation_mode : CitationMode? = nil,
          @safety_mode : SafetyMode? = nil,
          @priority : Int64? = nil,
          @top_k : Int64? = nil,
          @logprobs : Bool? = nil,
        )
        end

        # `citation_options.mode`.
        def citation_mode(mode : CitationMode) : self
          self.class.new(mode, @safety_mode, @priority, @top_k, @logprobs)
        end

        # `safety_mode`.
        def safety_mode(mode : SafetyMode) : self
          self.class.new(@citation_mode, mode, @priority, @top_k, @logprobs)
        end

        # `priority`.
        def priority(priority : Int64) : self
          self.class.new(@citation_mode, @safety_mode, priority, @top_k, @logprobs)
        end

        # `k`.
        def top_k(top_k : Int64) : self
          self.class.new(@citation_mode, @safety_mode, @priority, top_k, @logprobs)
        end

        # `logprobs`.
        def logprobs(logprobs : Bool) : self
          self.class.new(@citation_mode, @safety_mode, @priority, @top_k, logprobs)
        end

        # The object the section carries, with the unset fields left out. The
        # citation mode is nested under `citation_options`, as the API spells it,
        # and `top_k` is sent as `k`; `false` is a set value, so it is written.
        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          if mode = @citation_mode
            fields["citation_options"] = JSON::Any.new({"mode" => JSON::Any.new(mode.to_wire)})
          end
          if mode = @safety_mode
            fields["safety_mode"] = JSON::Any.new(mode.to_wire)
          end
          unless @priority.nil?
            fields["priority"] = JSON::Any.new(@priority)
          end
          unless @top_k.nil?
            fields["k"] = JSON::Any.new(@top_k)
          end
          unless @logprobs.nil?
            fields["logprobs"] = JSON::Any.new(@logprobs)
          end
          JSON::Any.new(fields)
        end
      end

      # The fields of a Cohere reply the fold does not normalize. Every field but
      # `id` comes from a native chat API reply; a Compatibility API reply leaves
      # it nil.
      struct CohereExtras
        include Crig::Completion::Options::ReplyExtras

        # `id`, on both routes.
        getter id : String?
        # `finish_reason` as Cohere spells it (`COMPLETE`, `MAX_TOKENS`, ...).
        getter finish_reason : String?
        # `usage.billed_units`.
        getter billed_units : Extension::BilledUnits?
        # `usage.tokens`.
        getter tokens : Extension::Tokens?
        # `usage.cached_tokens`: the part of `tokens.input_tokens` read from the
        # cache, which `billed_units` leaves out.
        getter cached_tokens : Float64?
        # `message.tool_plan`: the model's plan before its tool calls.
        getter tool_plan : String?
        # `logprobs`, when `CohereOptions#logprobs` asked for them.
        getter logprobs : Array(Extension::Logprob)?

        def initialize(
          @id : String? = nil,
          @finish_reason : String? = nil,
          @billed_units : Extension::BilledUnits? = nil,
          @tokens : Extension::Tokens? = nil,
          @cached_tokens : Float64? = nil,
          @tool_plan : String? = nil,
          @logprobs : Array(Extension::Logprob)? = nil,
        )
        end

        # Read the view from `raw`, the reply's document. Cohere's extra fields
        # sit beside the normalized answer on the native route, so the read
        # states no API and reads an empty view — not an error — from a
        # Compatibility reply.
        def self.from_reply(_api : String, raw : JSON::Any) : self
          fields = Crig::Completion::Options
          new(
            id: fields.reply_text(raw, "/id"),
            finish_reason: fields.reply_text(raw, "/finish_reason"),
            billed_units: fields.reply_typed(raw, "/usage/billed_units", Extension::BilledUnits),
            tokens: fields.reply_typed(raw, "/usage/tokens", Extension::Tokens),
            cached_tokens: fields.reply_number(raw, "/usage/cached_tokens"),
            tool_plan: fields.reply_text(raw, "/message/tool_plan"),
            logprobs: fields.reply_array(raw, "/logprobs").try do |items|
              items.map { |item| Extension::Logprob.from_json(item.to_json) }
            end,
          )
        end
      end
    end
  end
end
