module Crig
  def self.resolve_output_mode(
    has_schema : Bool,
    has_executable_tools : Bool,
    output_tool_callable : Bool,
    provider_composes_native : Bool,
    requested : OutputMode,
  ) : OutputMode
    if !has_schema
      return OutputMode::Native
    end

    case requested
    in OutputMode::Native   then OutputMode::Native
    in OutputMode::Prompted then OutputMode::Prompted
    in OutputMode::Tool
      output_tool_callable ? OutputMode::Tool : OutputMode::Native
    in OutputMode::Auto
      if has_executable_tools && output_tool_callable && !provider_composes_native
        OutputMode::Tool
      else
        OutputMode::Native
      end
    end
  end

  # Whether a tool choice forces a specific tool (`Required` or `Specific`).
  def self.forced_tool_choice?(tool_choice : Completion::ToolChoice?) : Bool
    tool_choice.try(&.required?) || tool_choice.try(&.specific?) || false
  end

  private def self.active_tools_hint(active_tools_caused : Bool) : String
    if active_tools_caused
      " A per-turn `active_tools` allow-list narrowed the advertised tools this turn; set a compatible `tool_choice` in the same `RequestPatch`, or widen `active_tools`."
    else
      ""
    end
  end

  private def self.resolve_tool_choice_required(
    has_advertised_tool : Bool,
    pre_filter_tool_names : Set(String)?,
    executable_tool_names : Set(String),
  ) : Set(String)
    unless has_advertised_tool
      active_tools_caused = pre_filter_tool_names.try { |names| !names.empty? } || false
      hint = active_tools_hint(active_tools_caused)
      raise Crig::ProviderError.request("ToolChoice::Required forces the model to call a tool, but no tools are advertised this turn.#{hint}")
    end
    executable_tool_names.clone
  end

  private def self.resolve_tool_choice_specific(
    function_names : Array(String),
    executable_tool_names : Set(String),
    output_tool_name : String?,
    pre_filter_tool_names : Set(String)?,
  ) : Set(String)
    if function_names.empty?
      raise Crig::ProviderError.request("ToolChoice::Specific requires at least one function name")
    end
    requested = function_names.to_set
    missing = function_names.reject do |name|
      executable_tool_names.includes?(name) || output_tool_name == name
    end
    unless missing.empty?
      advertised = executable_tool_names.to_a + (output_tool_name ? [output_tool_name] : [] of String)
      active_tools_caused = pre_filter_tool_names.try { |names| missing.any? { |name| names.includes?(name) } } || false
      hint = active_tools_hint(active_tools_caused)
      raise Crig::ProviderError.request("ToolChoice::Specific requested tool names not advertised this turn: #{missing}. Advertised: #{advertised}.#{hint}")
    end
    requested
  end

  def self.allowed_tool_names_for_choice(
    executable_tool_names : Set(String),
    tool_choice : Completion::ToolChoice?,
    output_tool_name : String?,
    pre_filter_tool_names : Set(String)?,
  ) : Set(String)
    has_advertised_tool = !executable_tool_names.empty? || !output_tool_name.nil?

    allowed = case tool_choice
              when nil
                executable_tool_names.clone
              when Completion::ToolChoice
                if tool_choice.auto?
                  executable_tool_names.clone
                elsif tool_choice.required?
                  resolve_tool_choice_required(has_advertised_tool, pre_filter_tool_names, executable_tool_names)
                elsif tool_choice.none?
                  Set(String).new
                elsif tool_choice.specific?
                  resolve_tool_choice_specific(tool_choice.function_names.map(&.to_s), executable_tool_names, output_tool_name, pre_filter_tool_names)
                else
                  executable_tool_names.clone
                end
              else
                executable_tool_names.clone
              end

    if filter = pre_filter_tool_names
      allowed &= filter
    end

    allowed
  end

  struct PreparedCompletionRequest(M)
    getter builder : Completion::Request::CompletionRequestBuilder
    getter executable_tool_names : Set(String)
    getter allowed_tool_names : Set(String)
    getter output_tool_name : String?
    getter output_schema : JSON::Any?
    # The output cap that this prepared request will send to the provider.
    # Preserve it before the builder is consumed so model-turn hooks can report
    # the exact per-attempt budget (matching rig-agent v0.42).
    getter max_tokens : UInt64?

    def initialize(
      @builder : Completion::Request::CompletionRequestBuilder,
      @executable_tool_names : Set(String),
      @allowed_tool_names : Set(String),
      @output_tool_name : String? = nil,
      @output_schema : JSON::Any? = nil,
      @max_tokens : UInt64? = nil,
    )
    end

    # Build a PreparedCompletionRequest from agent and patch parameters.
    # Mirrors upstream build_prepared_completion_request.
    # ameba:disable Metrics/CyclomaticComplexity
    def self.build(
      model,
      prompt : Completion::Message,
      chat_history : Array(Completion::Message),
      preamble : String?,
      static_context : Array(Completion::Request::Document),
      temperature : Float64?,
      max_tokens : Int64?,
      additional_params : JSON::Any?,
      tool_choice : Completion::ToolChoice?,
      tool_defs : Array(Completion::ToolDefinition),
      output_schema : JSON::Any?,
      output_mode : OutputMode,
      committed_output_tool : String?,
      patch : RequestPatch?,
      output_tool_description : String = Crig::StructuredOutput::OUTPUT_TOOL_DESCRIPTION,
      augment_output_preamble : Bool = true,
    ) : self
      # Apply patch overrides
      effective_preamble = patch.try(&.preamble) || preamble
      effective_temp = patch.try(&.temperature) || temperature
      effective_tokens = patch.try(&.max_tokens) || max_tokens
      effective_choice = patch.try(&.tool_choice) || tool_choice
      effective_additional = if patch_additional = patch.try(&.additional_params)
                               if additional_params
                                 Crig::JSONUtils.merge(additional_params, patch_additional)
                               else
                                 patch_additional
                               end
                             else
                               additional_params
                             end

      # Native operation models expose call/stream; older model adapters also
      # state structured-output capabilities. No capability is inferred from a wire.
      rejects_forced = model.responds_to?(:rejects_forced_tool_choice?) ? model.rejects_forced_tool_choice? : false
      composes_native = model.responds_to?(:composes_native_output_with_tools?) ? model.composes_native_output_with_tools? : false

      # Rig's own structured-output flow (the extractor) forces its output
      # tool. A model that answers a forced tool choice with an error cannot
      # take that force, so drop it and tell the model how to answer instead
      # (upstream #2632, `unforce_output_tool`).
      unforced_native = false
      if (output_tool = committed_output_tool) &&
         rejects_forced &&
         Crig.forced_tool_choice?(effective_choice) &&
         output_schema
        effective_choice = nil
        if composes_native
          unforced_native = true
          line = "The `#{output_tool}` tool is not available for this model. " \
                 "Reply with only the JSON object you would have passed to it."
        else
          line = "Call the `#{output_tool}` tool with your answer instead of replying in text."
        end
        effective_preamble = effective_preamble ? "#{effective_preamble}\n\n#{line}" : line
      end

      # Resolve the effective output mode (upstream `prepare_request`). The
      # synthetic output tool is named against the full advertised set, and the
      # mode is resolved against that exact name so a `Specific` choice can
      # permit it. A committed name prevents changing output mode mid-run.
      effective_tool_defs = tool_defs.dup
      executable_names = effective_tool_defs.map(&.name.to_s).to_set
      pre_filter = patch.try(&.active_tools).try(&.to_set)
      candidate_output_tool = if !unforced_native && (committed = committed_output_tool)
                                committed
                              else
                                taken = pre_filter || executable_names
                                StructuredOutput.output_tool_name { |name| taken.includes?(name) }
                              end

      has_schema = !output_schema.nil?
      resolved_mode = if !unforced_native && committed_output_tool && has_schema
                        OutputMode::Tool
                      else
                        Crig.resolve_output_mode(
                          has_schema,
                          !executable_names.empty?,
                          !unforced_native &&
                          StructuredOutput.output_tool_callable(effective_choice, candidate_output_tool),
                          composes_native,
                          output_mode,
                        )
                      end
      resolved_mode = OutputMode::Native if unforced_native

      output_tool_name = resolved_mode.tool? ? candidate_output_tool : nil

      # A later real tool may collide with a pinned output name; reject it
      # before a real tool call can be mistaken for run finalization.
      if (name = output_tool_name) && executable_names.includes?(name)
        raise Crig::ProviderError.request(
          "real tool `#{name}` conflicts with the structured-output tool reserved for this run; " \
          "rename or remove the real tool, exclude it with `active_tools`, or make it visible " \
          "before starting a new run so Rig can reserve a different output-tool name")
      end

      # What the model is told about answering: the output-tool augmentation in
      # tool mode, the prompted-JSON instruction in prompted mode.
      instruction = case resolved_mode
                    in .tool?
                      if augment_output_preamble && (name = output_tool_name)
                        StructuredOutput.output_tool_augmentation(name)
                      end
                    in .prompted?
                      output_schema.try do |schema|
                        StructuredOutput.prompted_augmentation(
                          Crig::JSONUtils.to_canonical_string(schema))
                      end
                    in .native?, .auto?
                      nil
                    end
      if instruction
        effective_preamble = if base = effective_preamble
                               "#{base}#{StructuredOutput::AUGMENTATION_SEPARATOR}#{instruction}"
                             else
                               instruction
                             end
      end

      if (name = output_tool_name) && (schema = output_schema)
        effective_tool_defs << Completion::ToolDefinition.new(
          name: name,
          description: output_tool_description,
          parameters: schema,
        )
      end

      # Build the request builder
      builder = model.responds_to?(:completion_request) ? model.completion_request(prompt) : Completion::Request::CompletionRequestBuilder.new(prompt)
      builder = builder.messages(chat_history).tools(effective_tool_defs)
      builder = builder.preamble(effective_preamble) if effective_preamble
      builder = builder.temperature(effective_temp) if effective_temp
      builder = builder.max_tokens(effective_tokens.to_i64) if effective_tokens
      builder = builder.tool_choice(effective_choice) if effective_choice
      builder = builder.additional_params_opt(effective_additional) if effective_additional
      builder = builder.output_schema_opt(output_schema) unless output_tool_name
      builder = builder.documents(static_context) unless static_context.empty?

      # Determine allowed tool names
      allowed = Crig.allowed_tool_names_for_choice(
        executable_names, effective_choice, output_tool_name, pre_filter)

      # The output tool must be allowed (so it is not flagged as an invalid
      # tool call) even though it is not executable.
      if name = output_tool_name
        allowed << name
      end

      # Apply active_tools filter
      if active = pre_filter
        allowed &= active
      end

      new(builder, executable_names, allowed, output_tool_name, output_schema, effective_tokens.try(&.to_u64))
    end
  end
end
