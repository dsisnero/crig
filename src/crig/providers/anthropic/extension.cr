require "json"
require "../../completion/options/extension_options"
require "../../completion/options/provider_extension"
require "../../completion/options/reply_extras"
require "../anthropic"

module Crig
  module Providers
    module Anthropic
      # Anthropic's typed request options and reply extras (upstream
      # `providers/anthropic/extension.rs`, v0.44 #2750). It lives in its own
      # `extension` module because that is the only place a typed view may live
      # (`spec/crig/completion/extras_off_decode_path_spec.cr`, Guarantee 3).
      #
      # The Messages API is its one route, so every option is in the shared
      # section. A field marked "+ beta" needs its `anthropic-beta` flag on the
      # configuration; the seven flags below are what the API documents for those
      # fields, and no wire sets them: the caller names them with
      # `AnthropicConfig#with_beta`, as upstream does.
      module Extension
        include Crig::Completion::Options::ProviderExtension

        # The provider key: the name Anthropic's Messages wire reports.
        PROVIDER = Crig::Providers::Anthropic::Wire::Dialects::ANTHROPIC.name
        # The request options.
        alias Options = AnthropicOptions
        # The typed view of a reply.
        alias Extras = AnthropicExtras

        # The `anthropic-beta` flag fast mode needs.
        FAST_MODE_BETA = "fast-mode-2026-02-01"
        # The `anthropic-beta` flag task budgets need.
        TASK_BUDGETS_BETA = "task-budgets-2026-03-13"
        # The `anthropic-beta` flag `Fallbacks.default` needs.
        SERVER_SIDE_FALLBACK_BETA = "server-side-fallback-2026-07-01"
        # The `anthropic-beta` flag `Fallbacks.models` needs.
        SERVER_SIDE_FALLBACK_MODELS_BETA = "server-side-fallback-2026-06-01"
        # The `anthropic-beta` flag context editing needs.
        CONTEXT_MANAGEMENT_BETA = "context-management-2025-06-27"
        # The `anthropic-beta` flag the MCP connector needs.
        MCP_CLIENT_BETA = "mcp-client-2025-11-20"
        # The `anthropic-beta` flag cache diagnostics need.
        CACHE_DIAGNOSIS_BETA = "cache-diagnosis-2026-04-07"

        # The models fast mode runs on.
        FAST_MODELS = [CLAUDE_OPUS_5_5, CLAUDE_OPUS_5, CLAUDE_OPUS_4_8]
      end

      # Anthropic's request options, all sent on the Messages route.
      struct AnthropicOptions
        include Crig::Completion::Options::ExtensionOptions

        # The fields every route sends.
        getter shared : AnthropicShared

        def initialize(@shared : AnthropicShared = AnthropicShared.new)
        end

        # The key the request stores these options under.
        def provider : String
          Extension::PROVIDER
        end

        # The shared section, with the unset options left out.
        def sections : Hash(String, JSON::Any)
          {Crig::Completion::Options::ProviderOptions::SHARED => @shared.to_json_value}
        end

        # `top_k` on a model that fixes its sampling, and fast mode on a listed
        # model that does not offer it. A model the catalog does not list is sent
        # everything (upstream `ExtensionOptions::unsupported`).
        def unsupported(
          target : Crig::Completion::Options::Mapper,
          request : Crig::Completion::Request::CompletionRequest,
        ) : Array(Tuple(String, String))
          model = Crig::Completion::Options::Merge.model_of(target, request)
          spec = Anthropic.claude_spec(model)
          return [] of Tuple(String, String) unless spec

          refused = [] of Tuple(String, String)
          if @shared.top_k && spec.sampling == Catalog::Sampling::Never
            refused << {"top_k", "this model does not take `top_k`"}
          end
          if @shared.speed == Speed::Fast && !Extension::FAST_MODELS.includes?(spec.id)
            refused << {"speed", "fast mode runs on Claude Opus 5.5, Opus 5 and Opus 4.8 only"}
          end
          refused
        end

        # Sample from the `k` most likely tokens.
        def top_k(k : Int32) : self
          self.class.new(@shared.top_k(k))
        end

        # Name the end user, an opaque id of at most 512 characters.
        def metadata_user_id(user_id : String) : self
          self.class.new(@shared.metadata_user_id(user_id))
        end

        # Say where inference runs.
        def inference_geo(geo : InferenceGeo) : self
          self.class.new(@shared.inference_geo(geo))
        end

        # Ask for fast mode, at its own price.
        def speed(speed : Speed) : self
          self.class.new(@shared.speed(speed))
        end

        # Pace an agentic loop by `budget`.
        def task_budget(budget : TaskBudget) : self
          self.class.new(@shared.task_budget(budget))
        end

        # Re-run a refused request on the models `fallbacks` names.
        def fallbacks(fallbacks : Fallbacks) : self
          self.class.new(@shared.fallbacks(fallbacks))
        end

        # Run code in container `id`, in place of the one the history names.
        def container(id : String) : self
          self.class.new(@shared.container(id))
        end

        # Run code in the container `param` describes.
        def container(param : ContainerParam) : self
          self.class.new(@shared.container(param))
        end

        # Apply `context_management`'s edits before the model reads the history.
        def context_management(context_management : ContextManagement) : self
          self.class.new(@shared.context_management(context_management))
        end

        # Add one remote MCP server.
        def mcp_server(server : McpServer) : self
          self.class.new(@shared.mcp_server(server))
        end

        # Name the previous reply's id, or null on a conversation's first request.
        def diagnostics_previous_message_id(previous : String?) : self
          self.class.new(@shared.diagnostics_previous_message_id(previous))
        end
      end

      # The fields of `AnthropicOptions`. Each unset field is left out of the
      # body.
      struct AnthropicShared
        # Sample from the `k` most likely tokens. Refused on models that fix
        # their sampling.
        getter top_k : Int32?
        # `metadata.user_id`: an opaque id of the end user.
        getter metadata_user_id : String?
        # `inference_geo`: where inference runs.
        getter inference_geo : InferenceGeo?
        # `speed`: `Fast` is available on Opus 5.5, Opus 5 and Opus 4.8 only, and
        # needs `Extension::FAST_MODE_BETA`.
        getter speed : Speed?
        # `output_config.task_budget`: needs `Extension::TASK_BUDGETS_BETA`.
        getter task_budget : TaskBudget?
        # `fallbacks`: the models a refused request is re-run on; each form needs
        # its own flag (`SERVER_SIDE_FALLBACK_BETA`/`_MODELS_BETA`).
        getter fallbacks : Fallbacks?
        # `container`: the code-execution container to reuse, or the skills to
        # load into one. It replaces the container the history names.
        getter container : ContainerParam?
        # `context_management`: needs `Extension::CONTEXT_MANAGEMENT_BETA`.
        getter context_management : ContextManagement?
        # `mcp_servers`: the remote servers the API connects to. Each needs
        # `Extension::MCP_CLIENT_BETA` and an `mcp_toolset` tool naming it.
        getter mcp_servers : Array(McpServer)
        # `diagnostics.previous_message_id`: a null on a conversation's first
        # request, the previous reply's id after it. It needs
        # `Extension::CACHE_DIAGNOSIS_BETA`.
        getter diagnostics_previous_message_id : String?
        # Whether `diagnostics` is sent at all: upstream holds `Option<Option<_>>`,
        # so a null is a set value and an unset one writes nothing.
        getter? diagnostics : Bool

        def initialize(
          @top_k : Int32? = nil,
          @metadata_user_id : String? = nil,
          @inference_geo : InferenceGeo? = nil,
          @speed : Speed? = nil,
          @task_budget : TaskBudget? = nil,
          @fallbacks : Fallbacks? = nil,
          @container : ContainerParam? = nil,
          @context_management : ContextManagement? = nil,
          @mcp_servers : Array(McpServer) = [] of McpServer,
          @diagnostics_previous_message_id : String? = nil,
          @diagnostics : Bool = false,
        )
        end

        # Sample from the `k` most likely tokens.
        def top_k(k : Int32) : self
          copy(top_k: k)
        end

        # Name the end user.
        def metadata_user_id(user_id : String) : self
          copy(metadata_user_id: user_id)
        end

        # Say where inference runs.
        def inference_geo(geo : InferenceGeo) : self
          copy(inference_geo: geo)
        end

        # Ask for fast mode.
        def speed(speed : Speed) : self
          copy(speed: speed)
        end

        # Pace an agentic loop by `budget`.
        def task_budget(budget : TaskBudget) : self
          copy(task_budget: budget)
        end

        # Re-run a refused request on the models `fallbacks` names.
        def fallbacks(fallbacks : Fallbacks) : self
          copy(fallbacks: fallbacks)
        end

        # Run code in an existing container, or in one with the skills loaded.
        def container(id : String) : self
          copy(container: ContainerParam.id(id))
        end

        # Run code in the container `param` describes.
        def container(param : ContainerParam) : self
          copy(container: param)
        end

        # Apply the edits before the model reads the history.
        def context_management(context_management : ContextManagement) : self
          copy(context_management: context_management)
        end

        # Add one remote MCP server.
        def mcp_server(server : McpServer) : self
          copy(mcp_servers: @mcp_servers + [server])
        end

        # Name the previous reply's id, or null on a conversation's first
        # request.
        def diagnostics_previous_message_id(previous : String?) : self
          copy(diagnostics_previous_message_id: previous, diagnostics: true)
        end

        # The object the body carries, with the unset options left out. The
        # fields the API nests are written nested here, once, so a wire reads one
        # object per section.
        def to_json_value : JSON::Any
          shared = {} of String => JSON::Any
          if value = @top_k
            shared["top_k"] = JSON::Any.new(value.to_i64)
          end
          if user_id = @metadata_user_id
            shared["metadata"] = JSON::Any.new({"user_id" => JSON::Any.new(user_id)})
          end
          if value = @inference_geo
            shared["inference_geo"] = JSON::Any.new(value.to_wire)
          end
          if value = @speed
            shared["speed"] = JSON::Any.new(value.to_wire)
          end
          if budget = @task_budget
            shared["output_config"] = JSON::Any.new({"task_budget" => budget.to_json_value})
          end
          if value = @fallbacks
            shared["fallbacks"] = value.to_json_value
          end
          if value = @container
            shared["container"] = value.to_json_value
          end
          if value = @context_management
            shared["context_management"] = value.to_json_value
          end
          unless @mcp_servers.empty?
            shared["mcp_servers"] = JSON::Any.new(@mcp_servers.map(&.to_json_value))
          end
          if @diagnostics
            shared["diagnostics"] = JSON::Any.new(
              {"previous_message_id" => JSON::Any.new(@diagnostics_previous_message_id)},
            )
          end
          JSON::Any.new(shared)
        end

        private def copy(
          top_k : Int32? = @top_k,
          metadata_user_id : String? = @metadata_user_id,
          inference_geo : InferenceGeo? = @inference_geo,
          speed : Speed? = @speed,
          task_budget : TaskBudget? = @task_budget,
          fallbacks : Fallbacks? = @fallbacks,
          container : ContainerParam? = @container,
          context_management : ContextManagement? = @context_management,
          mcp_servers : Array(McpServer) = @mcp_servers,
          diagnostics_previous_message_id : String? = @diagnostics_previous_message_id,
          diagnostics : Bool = @diagnostics,
        ) : self
          self.class.new(
            top_k, metadata_user_id, inference_geo, speed, task_budget, fallbacks, container,
            context_management, mcp_servers, diagnostics_previous_message_id, diagnostics,
          )
        end
      end

      # Where inference runs.
      enum InferenceGeo
        # `"us"`: in the United States only.
        Us
        # `"global"`: anywhere.
        Global

        # The lower-case word the API reads.
        def to_wire : String
          case self
          in .us?     then "us"
          in .global? then "global"
          end
        end
      end

      # The output speed.
      enum Speed
        # `"standard"`.
        Standard
        # `"fast"`: fast mode, at its own price.
        Fast

        # The lower-case word the API reads.
        def to_wire : String
          case self
          in .standard? then "standard"
          in .fast?     then "fast"
          end
        end
      end

      # A token budget the model paces an agentic loop by, at least 20000 tokens.
      struct TaskBudget
        # The whole budget.
        getter total : Int32
        # What is left of it, when history was rewritten and the server can no
        # longer count it.
        getter remaining : Int32?

        # A budget of `total` tokens the server counts down.
        def initialize(@total : Int32, @remaining : Int32? = nil)
        end

        # `self` with `remaining` tokens left.
        def remaining(remaining : Int32) : self
          self.class.new(@total, remaining)
        end

        # The object the body carries: the token count with its `type` tag.
        def to_json_value : JSON::Any
          fields = {"type" => JSON::Any.new("tokens"), "total" => JSON::Any.new(@total.to_i64)}
          if left = @remaining
            fields["remaining"] = JSON::Any.new(left.to_i64)
          end
          JSON::Any.new(fields)
        end
      end

      # The models a refused request is re-run on. Upstream's tagged enum
      # (`Default` and `Models(Vec<String>)`); the port states the two forms as a
      # kind and its list, writing the same objects.
      struct Fallbacks
        # Which form this is.
        enum Kind
          # `"default"`: Anthropic picks by refusal category.
          Default
          # These models, in order.
          Models
        end

        # The form.
        getter kind : Kind
        # The models, when `Kind::Models`.
        getter models : Array(String)

        private def initialize(@kind : Kind, @models : Array(String) = [] of String)
        end

        # Anthropic picks the fallback by refusal category.
        def self.default : self
          new(Kind::Default)
        end

        # Fall back to `models`, in order.
        def self.models(models : Enumerable(String)) : self
          new(Kind::Models, models.to_a)
        end

        # The string or the list the body carries.
        def to_json_value : JSON::Any
          case @kind
          in .default?
            JSON::Any.new("default")
          in .models?
            JSON::Any.new(@models.map { |model| JSON::Any.new({"model" => JSON::Any.new(model)}) })
          end
        end
      end

      # The container a request runs code in: an existing container's id, or a
      # container with skills loaded. Upstream's untagged enum; the port states
      # the two forms as a kind and its fields, writing the same object.
      struct ContainerParam
        # Which form this is.
        enum Kind
          # An existing container's id, written as the bare string.
          Id
          # A container with skills loaded.
          Skills
        end

        # The form.
        getter kind : Kind
        # The container to reuse, when `Kind::Skills`.
        getter id : String?
        # The skills to load, when `Kind::Skills`.
        getter skills : Array(Skill)

        private def initialize(
          @kind : Kind,
          @id : String? = nil,
          @skills : Array(Skill) = [] of Skill,
        )
        end

        # An existing container's id.
        def self.id(id : String) : self
          new(Kind::Id, id: id)
        end

        # A container with `skills` loaded, reusing container `id` when given.
        def self.skills(skills : Enumerable(Skill), id : String? = nil) : self
          new(Kind::Skills, id: id, skills: skills.to_a)
        end

        # The string or the object the body carries.
        def to_json_value : JSON::Any
          case @kind
          in .id?
            JSON::Any.new(@id || "")
          in .skills?
            fields = {} of String => JSON::Any
            if value = @id
              fields["id"] = JSON::Any.new(value)
            end
            fields["skills"] = JSON::Any.new(@skills.map(&.to_json_value))
            JSON::Any.new(fields)
          end
        end
      end

      # A skill loaded into a container.
      struct Skill
        # Who publishes it.
        getter kind : SkillKind
        # Its id: a prebuilt skill's name or a custom skill's id.
        getter skill_id : String
        # Its version, such as `"latest"`.
        getter version : String?

        # The skill `skill_id` from `kind`, at its latest version.
        def initialize(@kind : SkillKind, @skill_id : String, @version : String? = nil)
        end

        # `self` at `version`.
        def version(version : String) : self
          self.class.new(@kind, @skill_id, version)
        end

        # The object the body carries, with the unset version left out.
        def to_json_value : JSON::Any
          fields = {
            "type"     => JSON::Any.new(@kind.to_wire),
            "skill_id" => JSON::Any.new(@skill_id),
          }
          if value = @version
            fields["version"] = JSON::Any.new(value)
          end
          JSON::Any.new(fields)
        end
      end

      # Who publishes a skill.
      enum SkillKind
        # `"anthropic"`: a prebuilt skill.
        Anthropic
        # `"custom"`: one the organization uploaded.
        Custom

        # The lower-case word the API reads.
        def to_wire : String
          case self
          in .anthropic? then "anthropic"
          in .custom?    then "custom"
          end
        end
      end

      # Context editing: the edits the server applies before the model reads the
      # conversation.
      struct ContextManagement
        # Each edit as the API spells it; edits are versioned server types, so
        # they are carried as JSON.
        getter edits : Array(JSON::Any)

        # The edits `edits`.
        def initialize(@edits : Array(JSON::Any))
        end

        # The object the body carries.
        def to_json_value : JSON::Any
          JSON::Any.new({"edits" => JSON::Any.new(@edits)})
        end
      end

      # A remote MCP server the API connects to.
      struct McpServer
        # The server's URL.
        getter url : String
        # The name an `mcp_toolset` tool refers to it by.
        getter name : String
        # An OAuth token the API sends to it.
        getter authorization_token : String?

        # The server `name` at `url`, with no token.
        def initialize(@url : String, @name : String, @authorization_token : String? = nil)
        end

        # `self` with `token` sent to the server.
        def authorization_token(token : String) : self
          self.class.new(@url, @name, token)
        end

        # The object the body carries, with the unset token left out.
        def to_json_value : JSON::Any
          fields = {
            "type" => JSON::Any.new("url"),
            "url"  => JSON::Any.new(@url),
            "name" => JSON::Any.new(@name),
          }
          if token = @authorization_token
            fields["authorization_token"] = JSON::Any.new(token)
          end
          JSON::Any.new(fields)
        end
      end

      # The fields of an Anthropic Messages reply rig does not normalize. Each is
      # nil when the reply leaves it out.
      struct AnthropicExtras
        include Crig::Completion::Options::ReplyExtras

        # `stop_reason`, verbatim.
        getter stop_reason : String?
        # `stop_sequence`: the stop sequence the turn ended on.
        getter stop_sequence : String?
        # `stop_details`: why a refusal was declined.
        getter stop_details : StopDetails?
        # `usage.cache_creation`: the cache writes per lifetime. It is the type
        # the usage decode already reads, which is upstream's one
        # `CacheCreation`.
        getter cache_creation : Usage::CacheCreation?
        # `usage.service_tier`.
        getter service_tier : String?
        # `usage.inference_geo`: where inference ran.
        getter inference_geo : String?
        # `usage.speed`: the speed the reply ran at.
        getter speed : String?
        # `usage.server_tool_use`: the server tools' request counts.
        getter server_tool_use : ServerToolUse?
        # `container`: the code-execution container the reply ran in.
        getter container : Container?
        # The model a leading `fallback` block switched to, when the request was
        # refused and re-run on another model.
        getter fallback_model : String?

        def initialize(
          @stop_reason : String? = nil,
          @stop_sequence : String? = nil,
          @stop_details : StopDetails? = nil,
          @cache_creation : Usage::CacheCreation? = nil,
          @service_tier : String? = nil,
          @inference_geo : String? = nil,
          @speed : String? = nil,
          @server_tool_use : ServerToolUse? = nil,
          @container : Container? = nil,
          @fallback_model : String? = nil,
        )
        end

        # Read the view from `raw`, the reply's document on `api`. A document
        # from another route is an error, as upstream's guard makes it; a field
        # that is absent, null or an empty list is nil, and one of the wrong
        # shape is an error.
        def self.from_reply(api : String, raw : JSON::Any) : self
          stop = MessagesStop.read("Anthropic", api, raw)
          fields = Crig::Completion::Options
          new(
            stop_reason: stop.stop_reason,
            stop_sequence: stop.stop_sequence,
            stop_details: fields.reply_typed(raw, "/stop_details", StopDetails),
            cache_creation: fields.reply_typed(raw, "/usage/cache_creation", Usage::CacheCreation),
            service_tier: fields.reply_text(raw, "/usage/service_tier"),
            inference_geo: fields.reply_text(raw, "/usage/inference_geo"),
            speed: fields.reply_text(raw, "/usage/speed"),
            server_tool_use: fields.reply_typed(raw, "/usage/server_tool_use", ServerToolUse),
            container: fields.reply_typed(raw, "/container", Container),
            fallback_model: leading_fallback_model(fields.reply_array(raw, "/content")),
          )
        end

        # The model a leading `fallback` block switched to, or nil: only the
        # reply's first block reports a switch.
        private def self.leading_fallback_model(content : Array(JSON::Any)?) : String?
          block = content.try(&.first?)
          return unless block
          return unless block.as_h?.try(&.["type"]?).try(&.as_s?) == "fallback"

          Crig::Completion::Options.reply_text(block, "/to/model")
        end
      end

      # Why a reply was refused.
      struct StopDetails
        include JSON::Serializable

        # `type`: `"refusal"`.
        @[JSON::Field(key: "type")]
        getter kind : String = ""
        # The policy category, such as `"cyber"`.
        getter category : String? = nil
        # A readable explanation.
        getter explanation : String? = nil

        def initialize(
          @kind : String = "",
          @category : String? = nil,
          @explanation : String? = nil,
        )
        end
      end

      # How many requests the server tools made.
      struct ServerToolUse
        include JSON::Serializable

        # Web searches.
        getter web_search_requests : Int64 = 0_i64
        # Web fetches.
        getter web_fetch_requests : Int64 = 0_i64

        def initialize(
          @web_search_requests : Int64 = 0_i64,
          @web_fetch_requests : Int64 = 0_i64,
        )
        end
      end

      # A code-execution container a reply ran in.
      struct Container
        include JSON::Serializable

        # Its id, which a later request reuses.
        getter id : String = ""
        # When it expires, as an RFC 3339 time.
        getter expires_at : String = ""

        def initialize(@id : String = "", @expires_at : String = "")
        end
      end

      # The reply fields every Messages-format dialect returns, which the
      # dialects' extras read on this route (upstream's `pub(crate)`
      # `MessagesStop`; Z.AI's and Minimax's extras read it here too).
      struct MessagesStop
        include JSON::Serializable

        # `stop_reason`.
        getter stop_reason : String? = nil
        # `stop_sequence`.
        getter stop_sequence : String? = nil

        def initialize(@stop_reason : String? = nil, @stop_sequence : String? = nil)
        end

        # The stop fields of `raw`, a reply on `api`, for `provider`'s extras. A
        # document from another API is an error. The API is the one the Messages
        # wire's descriptor states (`"anthropic.messages"`), spelled here as
        # upstream spells its `MESSAGES_API`; a cell pins the two together, since
        # a constant would be read as a model id by Guarantee 4's walk.
        def self.read(provider : String, api : String, raw : JSON::Any) : self
          unless api == "anthropic.messages"
            raise JSON::ParseException.new(
              "#{provider} extras read a Messages reply, not one from `#{api}`", 0, 0,
            )
          end
          from_json(raw.to_json)
        end
      end
    end
  end
end
