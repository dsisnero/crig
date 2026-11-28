module Crig
  module Completion
    module Request
      # `params` with `provider_tools` appended to its `tools` key (upstream
      # `merge_provider_tools_into_additional_params`): a provider-hosted tool
      # lives in the passthrough payload, so a later `additional_params` that
      # names `tools` replaces it and a `nil` clears it.
      def self.provider_tools_in_params(
        params : JSON::Any?,
        provider_tools : Enumerable(ProviderToolDefinition),
      ) : JSON::Any
        fields = params.try(&.as_h?.try(&.dup)) || {} of String => JSON::Any
        existing = fields["tools"]?.try(&.as_a?.dup) || [] of JSON::Any
        fields["tools"] = JSON.parse((existing + provider_tools.map(&.to_json_value)).to_json)
        JSON.parse(fields.to_json)
      end

      # The keys `additional_params` carries that the request also sets as a
      # typed field (upstream `completion::request::shadowed_typed_fields`):
      # the provider's conversion decides precedence, so the builder names what
      # it is overriding instead of sending two spellings silently. `typed` is
      # each field's key and whether this request sets it; a non-object
      # passthrough shadows nothing.
      def self.shadowed_typed_fields(
        additional_params : JSON::Any?,
        typed : Enumerable(Tuple(String, Bool)),
      ) : Array(String)
        params = additional_params.try(&.as_h?)
        return [] of String unless params

        typed.select { |(key, set)| set && params.has_key?(key) }.map(&.[0])
      end

      struct ProviderToolDefinition
        include JSON::Serializable

        @[JSON::Field(key: "type")]
        getter kind : String
        include JSON::Serializable::Unmapped

        def initialize(@kind : String)
        end

        def with_config(key : String, value : JSON::Any) : self
          copy = self.class.from_json(to_json)
          copy.json_unmapped[key] = value
          copy
        end

        def to_json_value : JSON::Any
          JSON.parse(to_json)
        end
      end

      struct Document
        getter id : String
        getter text : String
        getter additional_props : Hash(String, String)

        def initialize(@id : String, @text : String, @additional_props : Hash(String, String) = {} of String => String)
        end

        def to_s(io : IO) : Nil
          io << "<file id: " << @id << ">\n"
          if @additional_props.empty?
            io << @text
          else
            metadata = @additional_props.to_a.sort_by(&.[0]).map { |key, value| %(#{key}: #{value.inspect}) }.join(" ")
            io << "<metadata " << metadata << " />\n"
            io << @text
          end
          io << "\n</file>\n"
        end

        # The document's wire form (upstream's derived serde): the id and the
        # text, with the metadata **flattened** into the document rather than
        # nested under a key. The map is written in key order, because Crystal's
        # `Hash` is insertion-ordered where the upstream map's iteration order is
        # arbitrary — a reader cannot tell the difference, and a writer should
        # not make one.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "id", @id
            json.field "text", @text
            @additional_props.keys.sort!.each do |key|
              json.field key, @additional_props[key]
            end
          end
        end

        # A read-back keeps every field it does not model out of the metadata:
        # `id` and `text` are the document's own, everything else is metadata.
        def self.new(pull : JSON::PullParser) : self
          value = JSON::Any.new(pull).as_h
          id = value["id"]?.try(&.as_s?)
          raise Crig::Completion::MessageError.new("A document requires its id") if id.nil?

          text = value["text"]?.try(&.as_s?)
          raise Crig::Completion::MessageError.new("A document requires its text") if text.nil?

          props = {} of String => String
          value.each do |key, entry|
            next if key == "id" || key == "text"

            props[key] = entry.as_s? || raise Crig::Completion::MessageError.new("A document's metadata must be strings")
          end

          new(id, text, props)
        end
      end

      struct CompletionRequest
        property? accept_unknown_finish_reasons : Bool
        getter model : String?
        getter preamble : String?
        getter chat_history : Array(Crig::Completion::Message)
        getter documents : Array(Document)
        getter tools : Array(Crig::Completion::ToolDefinition)
        getter provider_tools : Array(ProviderToolDefinition)
        getter temperature : Float64?
        getter max_tokens : Int64?
        getter tool_choice : Crig::Completion::ToolChoice?
        getter additional_params : JSON::Any?
        getter output_schema : JSON::Any?
        # Opt-in for sensitive request/response/tool content telemetry. Off by
        # default and never part of the wire form (upstream
        # `CompletionRequest::record_telemetry_content`).
        # ameba:disable Naming/QueryBoolMethods
        getter record_telemetry_content : Bool

        # Portable generation options (upstream `CompletionRequest::options`,
        # v0.44 #2750): stated once here, mapped to each wire's own JSON by its
        # `map_options`. They are written only when they differ from the default,
        # as upstream's `skip_serializing_if` does, so a request that sets none is
        # the document v0.43 wrote.
        getter options : Crig::Completion::Options::GenerationOptions

        # Typed per-provider request options (upstream
        # `CompletionRequest::provider_options`, v0.44 #2750): one entry per
        # provider, read only by the wire whose provider names it. Written only
        # when a provider has an entry.
        getter provider_options : Crig::Completion::Options::ProviderOptions

        # ameba:enable Naming/QueryBoolMethods

        def initialize(
          @chat_history : Array(Crig::Completion::Message),
          @model : String? = nil,
          @preamble : String? = nil,
          @documents : Array(Document) = [] of Document,
          @tools : Array(Crig::Completion::ToolDefinition) = [] of Crig::Completion::ToolDefinition,
          @provider_tools : Array(ProviderToolDefinition) = [] of ProviderToolDefinition,
          @temperature : Float64? = nil,
          @max_tokens : Int64? = nil,
          @tool_choice : Crig::Completion::ToolChoice? = nil,
          @additional_params : JSON::Any? = nil,
          @output_schema : JSON::Any? = nil,
          @record_telemetry_content : Bool = false,
          @options : Crig::Completion::Options::GenerationOptions = Crig::Completion::Options::GenerationOptions.new,
          @provider_options : Crig::Completion::Options::ProviderOptions = Crig::Completion::Options::ProviderOptions.new,
          @accept_unknown_finish_reasons : Bool = false,
        )
        end

        # Compatibility constructor for the pre-v0.42 non-empty wrapper.
        def initialize(
          chat_history : Crig::OneOrMany(Crig::Completion::Message),
          model : String? = nil,
          preamble : String? = nil,
          documents : Array(Document) = [] of Document,
          tools : Array(Crig::Completion::ToolDefinition) = [] of Crig::Completion::ToolDefinition,
          provider_tools : Array(ProviderToolDefinition) = [] of ProviderToolDefinition,
          temperature : Float64? = nil,
          max_tokens : Int64? = nil,
          tool_choice : Crig::Completion::ToolChoice? = nil,
          additional_params : JSON::Any? = nil,
          output_schema : JSON::Any? = nil,
          record_telemetry_content : Bool = false,
          options : Crig::Completion::Options::GenerationOptions = Crig::Completion::Options::GenerationOptions.new,
          provider_options : Crig::Completion::Options::ProviderOptions = Crig::Completion::Options::ProviderOptions.new,
          accept_unknown_finish_reasons : Bool = false,
        )
          initialize(chat_history.to_a, model, preamble, documents, tools, provider_tools, temperature, max_tokens, tool_choice, additional_params, output_schema, record_telemetry_content, options, provider_options, accept_unknown_finish_reasons)
        end

        def accept_unknown_finish_reasons(accept : Bool) : self
          request = self
          request.accept_unknown_finish_reasons = accept
          request
        end

        # This request with `value` as its generation options (upstream's
        # `.options(options)` builder door): every other field is the original's,
        # so a caller can overlay a run's options on a model's request.
        def options(value : Crig::Completion::Options::GenerationOptions) : self
          self.class.new(
            @chat_history,
            @model,
            @preamble,
            @documents,
            @tools,
            @provider_tools,
            @temperature,
            @max_tokens,
            @tool_choice,
            @additional_params,
            @output_schema,
            @record_telemetry_content,
            value,
            @provider_options,
            @accept_unknown_finish_reasons,
          )
        end

        # This request with `options` stored as their provider's entry (upstream's
        # `.provider_option(options)`): every other field is the original's, so a
        # caller adds one provider's typed options without rebuilding the request.
        def provider_option(options : Crig::Completion::Options::ExtensionOptions) : self
          self.class.new(
            @chat_history,
            @model,
            @preamble,
            @documents,
            @tools,
            @provider_tools,
            @temperature,
            @max_tokens,
            @tool_choice,
            @additional_params,
            @output_schema,
            @record_telemetry_content,
            @options,
            @provider_options.set(options),
            @accept_unknown_finish_reasons,
          )
        end

        # The request's wire form (upstream's derived serde): every field, null
        # where absent, with documents flattened and the tool choice in the
        # type's own spelling. The port's `preamble` and `provider_tools` are not
        # upstream fields — a provider-hosted tool travels inside
        # `additional_params.tools` — so they stay off the wire, and a read-back
        # starts without them.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "accept_unknown_finish_reasons", true if @accept_unknown_finish_reasons
            json.field "model", @model
            json.field "chat_history" do
              json.array { @chat_history.each(&.to_json(json)) }
            end
            json.field "documents" do
              json.array { @documents.each(&.to_json(json)) }
            end
            json.field "tools" do
              json.array { @tools.each(&.to_json(json)) }
            end
            json.field "temperature", @temperature
            json.field "max_tokens", @max_tokens
            json.field "tool_choice" do
              if choice = @tool_choice
                choice.to_json(json)
              else
                json.null
              end
            end
            json.field "additional_params" do
              if params = @additional_params
                params.to_json(json)
              else
                json.null
              end
            end
            json.field "output_schema" do
              if schema = @output_schema
                schema.to_json(json)
              else
                json.null
              end
            end
            json.field "options", @options unless @options.default?
            json.field "provider_options", @provider_options unless @provider_options.empty?
          end
        end

        # A read-back requires every wire field, as upstream's derived serde
        # does: the writer always writes them, so a document missing one is not a
        # request this build wrote.
        def self.new(pull : JSON::PullParser) : self
          value = JSON::Any.new(pull).as_h

          new(
            required(value, "chat_history").as_a.map do |message|
              Crig::Completion::Message.from_json(message.to_json)
            end,
            model: optional_string(value, "model"),
            documents: required(value, "documents").as_a.map do |document|
              Document.from_json(document.to_json)
            end,
            tools: required(value, "tools").as_a.map do |tool|
              Crig::Completion::ToolDefinition.from_json(tool.to_json)
            end,
            temperature: optional_number(value, "temperature"),
            max_tokens: required(value, "max_tokens").as_i64?,
            tool_choice: optional_field(value, "tool_choice").try do |choice|
              Crig::Completion::ToolChoice.from_json(choice.to_json)
            end,
            additional_params: optional_field(value, "additional_params"),
            output_schema: optional_field(value, "output_schema"),
            # Upstream's `#[serde(default)]` on `options`: a document that states
            # none reads back with the default, and one that states `null` too.
            options: stored_options(value),
            # Upstream's `#[serde(default)]` on `provider_options`, as for
            # `options`.
            provider_options: stored_provider_options(value),
            accept_unknown_finish_reasons: value["accept_unknown_finish_reasons"]?.try(&.as_bool) || false,
          )
        end

        private def self.required(value : Hash(String, JSON::Any), key : String) : JSON::Any
          required = value[key]?
          raise Crig::Completion::MessageError.new("A completion request requires #{key}") if required.nil?

          required
        end

        # A field the document carries as `null` is absent, as an `Option` reads
        # it.
        private def self.optional_field(value : Hash(String, JSON::Any), key : String) : JSON::Any?
          raw = required(value, key)
          return if raw.raw.nil?

          raw
        end

        # The options a stored request states, or the default when it states none.
        private def self.stored_options(value : Hash(String, JSON::Any)) : Crig::Completion::Options::GenerationOptions
          stored = value["options"]?
          return Crig::Completion::Options::GenerationOptions.new if stored.nil? || stored.raw.nil?

          Crig::Completion::Options::GenerationOptions.from_json(stored.to_json)
        end

        # The per-provider options a stored request states, or none.
        private def self.stored_provider_options(value : Hash(String, JSON::Any)) : Crig::Completion::Options::ProviderOptions
          stored = value["provider_options"]?
          return Crig::Completion::Options::ProviderOptions.new if stored.nil? || stored.raw.nil?

          Crig::Completion::Options::ProviderOptions.from_json_value(stored)
        end

        private def self.optional_string(value : Hash(String, JSON::Any), key : String) : String?
          optional_field(value, key).try(&.as_s?)
        end

        private def self.optional_number(value : Hash(String, JSON::Any), key : String) : Float64?
          field = optional_field(value, key)
          return unless field

          case raw = field.raw
          when Float64 then raw
          when Int64   then raw.to_f64
          else
            raise Crig::Completion::MessageError.new("A completion request's #{key} must be a number")
          end
        end

        def output_schema_name : String?
          schema = @output_schema
          return unless schema
          schema["title"]?.try(&.as_s?) || "response_schema"
        end

        # Opt in to (or out of) sensitive content telemetry. See
        # `#record_telemetry_content`.
        def record_content_telemetry(enabled : Bool) : self
          CompletionRequest.new(
            @chat_history,
            @model,
            @preamble,
            @documents,
            @tools,
            @provider_tools,
            @temperature,
            @max_tokens,
            @tool_choice,
            @additional_params,
            @output_schema,
            enabled,
            @options,
            @provider_options,
            @accept_unknown_finish_reasons,
          )
        end

        # The system instructions of this request: the leading system message's
        # text, else the preamble, which is the message every wire sends first
        # (upstream reads the leading `Message::System` of `chat_history`).
        def system_instructions : String?
          if leading = @chat_history.first?
            if leading.role.system?
              text = leading.rag_text
              return text if text
            end
          end
          @preamble
        end

        # The conversation as the request sends it: the documents' message sits
        # after any leading system messages, so telemetry and the sent request
        # agree on placement (upstream `chat_history_with_documents`).
        def chat_history_with_documents : Array(Crig::Completion::Message)
          history = @chat_history.dup
          if documents = normalized_documents
            insert_at = history.index { |message| !message.role.system? } || history.size
            history.insert(insert_at, documents)
          end
          history
        end

        # The messages content telemetry records (upstream
        # `messages_for_telemetry`).
        def messages_for_telemetry : Array(Crig::Completion::Message)
          chat_history_with_documents
        end

        # This request as a service replaying reasoning `issuers` issued reads
        # it: assistant messages holding only reasoning none of them opens are
        # left out ([`Message#replays_to`], upstream #2580). Raises a request
        # error when nothing is left to send.
        def replayable_to(issuers : Enumerable(Crig::Completion::Issuer)) : self
          kept = @chat_history.select(&.replays_to(issuers))
          if kept.empty?
            raise Crig::ProviderError.request(
              "no message is left once reasoning another service issued is left out"
            )
          end
          CompletionRequest.new(
            kept,
            @model,
            @preamble,
            @documents,
            @tools,
            @provider_tools,
            @temperature,
            @max_tokens,
            @tool_choice,
            @additional_params,
            @output_schema,
            @record_telemetry_content,
            @options,
            @provider_options,
            @accept_unknown_finish_reasons,
          )
        end

        # Reject a request with no messages, a user or assistant message with no
        # content, or a tool result with no content blocks (upstream
        # `CompletionRequest::validate_message_content`). The error names the
        # role and index of the first offending message. Every wire rejects an
        # empty turn, so this turns a remote 400 into a local request error,
        # checked at the send boundary rather than at construction. `System`
        # content is a string and is not checked; a tool result holding one
        # empty text block is not empty.
        def validate_message_content : Nil
          if @chat_history.empty?
            raise Crig::ProviderError.request(
              "request has an empty chat history; providers require at least one message",
            )
          end

          @chat_history.each_with_index do |message, index|
            case message.role
            when .system?
              next
            when .assistant?
              if message.content.empty?
                raise Crig::ProviderError.request(
                  "assistant message at index #{index} has no content; providers reject empty content blocks",
                )
              end
            when .user?
              if message.content.empty?
                raise Crig::ProviderError.request(
                  "user message at index #{index} has no content; providers reject empty content blocks",
                )
              end
              message.content.each_with_index do |item, position|
                user_content = item.as?(Crig::Completion::UserContent)
                next unless user_content
                result = user_content.tool_result
                next unless result
                next unless result.content.empty?

                raise Crig::ProviderError.request(
                  "tool result for `#{result.name}` at index #{position} of the user message at index #{index} has no content; providers reject empty content blocks",
                )
              end
            end
          end
        end

        def normalized_documents : Crig::Completion::Message?
          return if @documents.empty?

          contents = @documents.map do |document|
            Crig::Completion::UserContent.new(
              Crig::Completion::UserContent::Kind::Document,
              document: Crig::Completion::Document.new(
                Crig::Completion::DocumentSourceKind.string(document.to_s),
                Crig::Completion::DocumentMediaType::TXT,
              ),
            )
          end

          Crig::Completion::Message.new(
            Crig::Completion::Message::Role::User,
            Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(
              contents.map { |content| content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) }
            ),
          )
        end

        def with_provider_tool(tool : ProviderToolDefinition) : self
          self.class.new(
            @chat_history,
            model: @model,
            preamble: @preamble,
            documents: @documents,
            tools: @tools,
            provider_tools: @provider_tools + [tool],
            temperature: @temperature,
            max_tokens: @max_tokens,
            tool_choice: @tool_choice,
            additional_params: with_provider_tools_in_params(@additional_params, @provider_tools + [tool]),
            output_schema: @output_schema,
            record_telemetry_content: @record_telemetry_content,
            options: @options,
            provider_options: @provider_options,
            accept_unknown_finish_reasons: @accept_unknown_finish_reasons,
          )
        end

        def with_provider_tools(tools : Array(ProviderToolDefinition)) : self
          tools.reduce(self) { |request, tool| request.with_provider_tool(tool) }
        end

        private def with_provider_tools_in_params(
          additional_params : JSON::Any?,
          provider_tools : Array(ProviderToolDefinition),
        ) : JSON::Any?
          Crig::Completion::Request.provider_tools_in_params(additional_params, provider_tools)
        end
      end

      struct CompletionRequestBuilder
        getter prompt : Crig::Completion::Message
        getter request_model : String?
        # The newest preamble a `preamble` call added; the ones it went ahead of
        # are `earlier_preambles`. `build` turns them into leading system turns
        # in that order (upstream's `preamble` inserts a `Message::System` at the
        # head of the history, so call order reverses).
        getter preamble : String?
        getter earlier_preambles : Array(String)
        getter chat_history : Array(Crig::Completion::Message)
        getter documents : Array(Document)
        getter tools : Array(Crig::Completion::ToolDefinition)
        getter provider_tools : Array(ProviderToolDefinition)
        getter temperature : Float64?
        getter max_tokens : Int64?
        getter tool_choice : Crig::Completion::ToolChoice?
        getter additional_params : JSON::Any?
        getter output_schema : JSON::Any?
        # ameba:disable Naming/QueryBoolMethods
        getter record_telemetry_content : Bool

        # ameba:enable Naming/QueryBoolMethods

        def initialize(
          @prompt : Crig::Completion::Message,
          @request_model : String? = nil,
          @preamble : String? = nil,
          @earlier_preambles : Array(String) = [] of String,
          @chat_history : Array(Crig::Completion::Message) = [] of Crig::Completion::Message,
          @documents : Array(Document) = [] of Document,
          @tools : Array(Crig::Completion::ToolDefinition) = [] of Crig::Completion::ToolDefinition,
          @provider_tools : Array(ProviderToolDefinition) = [] of ProviderToolDefinition,
          @temperature : Float64? = nil,
          @max_tokens : Int64? = nil,
          @tool_choice : Crig::Completion::ToolChoice? = nil,
          @additional_params : JSON::Any? = nil,
          @output_schema : JSON::Any? = nil,
          @record_telemetry_content : Bool = false,
        )
        end

        def self.new(prompt : Crig::Completion::Message | String) : self
          prompt_message = prompt.is_a?(String) ? Crig::Completion::Message.user(prompt) : prompt
          new(prompt_message)
        end

        def self.from_prompt(prompt : Crig::Completion::Message | String) : self
          new(prompt)
        end

        # A system turn ahead of everything else (upstream
        # `CompletionRequest::preamble`, which inserts a `Message::System` at the
        # head of the history). The setters apply in call order, so a second
        # preamble goes ahead of the first.
        def preamble(value : String) : self
          earlier = (@preamble ? [@preamble.as(String)] : [] of String) + @earlier_preambles
          self.class.new(@prompt, @request_model, value, earlier, @chat_history, @documents, @tools, @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def model(value : String) : self
          warn_if_shadowed("model", true)
          self.class.new(@prompt, value, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def model_opt(value : String?) : self
          warn_if_shadowed("model", !value.nil?)
          self.class.new(@prompt, value, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        # Drop every preamble a `preamble` call added. The port's convenience:
        # upstream has none, because its preamble *is* a history message.
        def without_preamble : self
          self.class.new(@prompt, @request_model, nil, [] of String, @chat_history, @documents, @tools, @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def message(value : Crig::Completion::Message) : self
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history + [value], @documents, @tools, @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def messages(values : Array(Crig::Completion::Message)) : self
          values.reduce(self) { |builder, value| builder.message(value) }
        end

        def document(value : Document) : self
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents + [value], @tools, @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def documents(values : Array(Document)) : self
          values.reduce(self) { |builder, value| builder.document(value) }
        end

        def tool(value : Crig::Completion::ToolDefinition) : self
          warn_if_shadowed("tools", @tools.empty?)
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools + [value], @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def tools(values : Array(Crig::Completion::ToolDefinition)) : self
          values.reduce(self) { |builder, value| builder.tool(value) }
        end

        def provider_tool(value : ProviderToolDefinition) : self
          provider_tools = @provider_tools + [value]
          self.class.new(
            @prompt,
            @request_model,
            @preamble,
            @earlier_preambles,
            @chat_history,
            @documents,
            @tools,
            provider_tools,
            @temperature,
            @max_tokens,
            @tool_choice,
            Crig::Completion::Request.provider_tools_in_params(@additional_params, [value]),
            @output_schema,
            @record_telemetry_content,
          )
        end

        def provider_tools(values : Array(ProviderToolDefinition)) : self
          values.reduce(self) { |builder, value| builder.provider_tool(value) }
        end

        def additional_params(value : JSON::Any) : self
          Crig::Completion::Request.shadowed_typed_fields(
            value,
            [
              {"temperature", !@temperature.nil?},
              {"max_tokens", !@max_tokens.nil?},
              {"tool_choice", !@tool_choice.nil?},
              {"model", !@request_model.nil?},
              {"tools", !@tools.empty?},
              {"response_format", !@output_schema.nil?},
            ],
          ).each { |key| warn_shadowed(key) }

          merged = @additional_params ? merge_json(@additional_params.as(JSON::Any), value) : value
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, provider_tools_after(value), @temperature, @max_tokens, @tool_choice, merged, @output_schema, @record_telemetry_content)
        end

        def additional_params_opt(value : JSON::Any?) : self
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, provider_tools_after(value), @temperature, @max_tokens, @tool_choice, value, @output_schema, @record_telemetry_content)
        end

        # The provider tools a request still carries after a passthrough
        # payload is set: a payload naming `tools` replaces them, and a `nil`
        # clears them, since they live in that payload (upstream keeps no
        # separate list).
        private def provider_tools_after(value : JSON::Any?) : Array(ProviderToolDefinition)
          return [] of ProviderToolDefinition if value.nil?
          return [] of ProviderToolDefinition if value.try(&.as_h?).try(&.has_key?("tools"))

          @provider_tools
        end

        def temperature(value : Float64) : self
          warn_if_shadowed("temperature", true)
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, value, @max_tokens, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def temperature_opt(value : Float64?) : self
          warn_if_shadowed("temperature", !value.nil?)
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, value, @max_tokens, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def max_tokens(value : Int64) : self
          warn_if_shadowed("max_tokens", true)
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, @temperature, value, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def max_tokens_opt(value : Int64?) : self
          warn_if_shadowed("max_tokens", !value.nil?)
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, @temperature, value, @tool_choice, @additional_params, @output_schema, @record_telemetry_content)
        end

        def tool_choice(value : Crig::Completion::ToolChoice) : self
          warn_if_shadowed("tool_choice", true)
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, @temperature, @max_tokens, value, @additional_params, @output_schema, @record_telemetry_content)
        end

        def output_schema(value : JSON::Any) : self
          warn_if_shadowed("response_format", true)
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, value, @record_telemetry_content)
        end

        def output_schema_opt(value : JSON::Any?) : self
          warn_if_shadowed("response_format", !value.nil?)
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, value, @record_telemetry_content)
        end

        # Opt in to sensitive content telemetry; every later builder step
        # carries the choice (upstream `record_content_telemetry`).
        def record_content_telemetry(enabled : Bool) : self
          self.class.new(@prompt, @request_model, @preamble, @earlier_preambles, @chat_history, @documents, @tools, @provider_tools, @temperature, @max_tokens, @tool_choice, @additional_params, @output_schema, enabled)
        end

        # The preambles as leading system turns, newest first (upstream's
        # insert-at-head order).
        private def preamble_messages : Array(Crig::Completion::Message)
          preambles = (@preamble ? [@preamble.as(String)] : [] of String) + @earlier_preambles
          preambles.map { |text| Crig::Completion::Message.system(text) }
        end

        def build : CompletionRequest
          CompletionRequest.new(
            preamble_messages + @chat_history + [@prompt],
            model: @request_model,
            preamble: nil,
            documents: @documents,
            tools: @tools,
            provider_tools: @provider_tools,
            temperature: @temperature,
            max_tokens: @max_tokens,
            tool_choice: @tool_choice,
            additional_params: @additional_params,
            output_schema: @output_schema,
            record_telemetry_content: @record_telemetry_content,
          )
        end

        def send(model)
          request = build
          request.validate_message_content
          model.completion(request)
        end

        def send_async(model)
          request = build
          request.validate_message_content
          model.completion_async(request)
        end

        def stream(model)
          request = build
          request.validate_message_content
          model.stream(request)
        end

        def stream_async(model)
          request = build
          request.validate_message_content
          model.stream_async(request)
        end

        # Log a typed field the passthrough already carries (upstream
        # `warn_if_shadowed`).
        private def warn_if_shadowed(key : String, set : Bool) : Nil
          return if Crig::Completion::Request.shadowed_typed_fields(@additional_params, [{key, set}]).empty?

          warn_shadowed(key)
        end

        # The provider decides how a passthrough `tools` or `response_format`
        # combines with the typed field; every other key overrides it
        # (upstream `warn_shadowed`).
        private def warn_shadowed(key : String) : Nil
          if key == "tools" || key == "response_format"
            Log.warn do
              "additional_params also carries `#{key}`; the provider decides how it combines with the typed field"
            end
          else
            Log.warn { "additional_params overrides the typed `#{key}` field set on the same request" }
          end
        end

        private def merge_json(left : JSON::Any, right : JSON::Any) : JSON::Any
          left_hash = left.as_h?
          right_hash = right.as_h?
          return right unless left_hash && right_hash

          merged = left_hash.dup
          right_hash.each do |key, value|
            merged[key] = if existing = merged[key]?
                            merge_json(existing, value)
                          else
                            value
                          end
          end

          JSON.parse(merged.to_json)
        end
      end
    end
  end
end
