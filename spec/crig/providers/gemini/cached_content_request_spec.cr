require "../../../spec_helper"

module Crig::Providers::Gemini
  def self.cache_probe_request(
    system : String? = nil,
    tools : Array(Tool)? = nil,
    tool_config : ToolConfig? = nil,
    additional : JSON::Any? = nil,
  ) : GenerateContentRequest
    contents = [Content.new([Part.text("hi")], role: Role::User)]
    system_instruction = system.try { |text| Content.new([Part.text(text)], role: Role::User) }
    GenerateContentRequest.new(
      contents,
      tools: tools,
      tool_config: tool_config,
      system_instruction: system_instruction,
      additional_params: additional,
    )
  end

  def self.cache_function_tool : Tool
    Tool.new([FunctionDeclaration.new("probe", "probe")])
  end

  def self.cache_validation_error(request : GenerateContentRequest, handle : String) : Crig::Completion::CompletionError
    begin
      request.with_cached_content(handle)
      raise "expected #{handle} to be refused"
    rescue error : Crig::Completion::CompletionError
      error
    end
  end

  describe GenerateContentRequest do
    describe "explicit cache handle validation (upstream #2375)" do
      it "rejects a bare id before the request goes out" do
        error = cache_validation_error(cache_probe_request, "abc123")
        error.message.not_nil!.should contain("cachedContents/<id>")
      end

      it "accepts a clean request and puts the handle on the wire" do
        request = cache_probe_request
        request.with_cached_content("cachedContents/abc123")

        body = JSON.parse(request.to_json)
        body["cachedContent"].as_s.should eq("cachedContents/abc123")
      end

      it "rejects a preamble alongside a cache handle locally" do
        request = cache_probe_request(system: "you are a helpful assistant")
        error = cache_validation_error(request, "cachedContents/abc123")

        message = error.message.not_nil!
        message.should contain("system instruction")
        message.should contain("cachedContents/abc123")
      end

      it "rejects tools alongside a cache handle and names the declarations-only caveat" do
        request = cache_probe_request(tools: [cache_function_tool])
        error = cache_validation_error(request, "cachedContents/abc123")

        message = error.message.not_nil!
        message.should contain("tools")
        message.should contain("declarations only")
        message.should contain("GenerateContent")
      end

      it "does not leak the declarations-only caveat onto a preamble conflict" do
        request = cache_probe_request(system: "you are terse")
        error = cache_validation_error(request, "cachedContents/abc123")

        error.message.not_nil!.should_not contain("declarations only")
      end

      it "rejects a provider-hosted tool without the declaration caveat" do
        request = cache_probe_request(
          additional: JSON.parse(%({"tools":[{"codeExecution":{}}]}))
        )
        error = cache_validation_error(request, "cachedContents/abc123")

        message = error.message.not_nil!
        message.should contain("also set tools")
        message.should_not contain("declarations only")
      end

      it "rejects two different handles" do
        request = cache_probe_request
        request.with_cached_content("cachedContents/first")
        error = cache_validation_error(request, "cachedContents/second")

        message = error.message.not_nil!
        message.should contain("set cached content twice")
        message.should contain("cachedContents/first")
        message.should contain("cachedContents/second")
      end
    end

    # Ported from `providers/gemini/completion/cached_content_conflict_matrix.rs`
    # (upstream #2379).
    describe "explicit cache handle conflict matrix (upstream #2379)" do
      handle = "cachedContents/matrix"

      it "classifies every combination of owned fields by the conflict clause" do
        checked = 0
        [false, true].each do |system|
          [false, true].each do |tools|
            [false, true].each do |tool_choice|
              request = cache_probe_request(
                system: system ? "you are terse" : nil,
                tools: tools ? [cache_function_tool] : nil,
                tool_config: tool_choice ? ToolConfig.new(FunctionCallingMode.new(FunctionCallingModeTag::Auto)) : nil,
              )

              if !system && !tools && !tool_choice
                request.with_cached_content(handle)
                JSON.parse(request.to_json)["cachedContent"].as_s.should eq(handle)
              else
                message = cache_validation_error(request, handle).message.not_nil!
                # The trailing sentence names all three fields unconditionally,
                # so assert against the conflict clause, which is the only part
                # that varies per cell.
                clause = message.split(". The cached content").first
                clause.should contain("system instruction") if system
                clause.includes?("tools").should eq(tools)
                clause.should contain("tool choice") if tool_choice
                message.should contain(handle)
              end
              checked += 1
            end
          end
        end
        checked.should eq(8)
      end

      it "validates handle syntax exhaustively" do
        {
          "cachedContents/abc123" => true,
          "cachedContents/"       => true,
          "abc123"                => false,
          ""                      => false,
          "cachedcontents/abc"    => false,
          "/cachedContents/abc"   => false,
          "models/abc"            => false,
          " cachedContents/abc"   => false,
        }.each do |handle_value, accepted|
          request = cache_probe_request
          if accepted
            request.with_cached_content(handle_value)
            JSON.parse(request.to_json)["cachedContent"].as_s.should eq(handle_value)
          else
            expect_raises(Crig::Completion::CompletionError) do
              request.with_cached_content(handle_value)
            end
          end
        end
      end
    end
  end
end
