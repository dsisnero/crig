module Crig::Providers::Gemini::Wire
  # Cache handles are removed from raw fields and validated after every layer.
  class GenerateContentCache < Crig::Completion::Options::BodyRewrite
    @handles = [] of String

    def initialize(@handle : String?)
    end

    def raw(fields : Hash(String, JSON::Any)) : Nil
      %w[cachedContent cached_content].each do |key|
        if value = fields.delete(key)
          name = value.as_s? || raise Crig::EncodeError.request("Gemini `additional_params.#{key}` should be a string, got #{value}")
          @handles << name
        end
      end
      fields.delete("generationConfig") if fields["generationConfig"]?.try(&.raw.nil?)
    end

    def apply(body : Hash(String, JSON::Any)) : Nil
      handles = @handles.dup
      handles << @handle.as(String) if @handle
      handles.each { |name| attach(body, name) }
    end

    private def present?(body : Hash(String, JSON::Any), keys : Array(String)) : Bool
      keys.any? { |key| body[key]?.try { |value| !value.raw.nil? } || false }
    end

    private def attach(body : Hash(String, JSON::Any), name : String) : Nil
      unless name.starts_with?("cachedContents/")
        raise Crig::EncodeError.request("gemini cached content handle should look like `cachedContents/<id>`, got `#{name}`")
      end
      if (existing = body["cachedContent"]?.try(&.as_s?)) && existing != name
        raise Crig::EncodeError.request("a Gemini request set cached content twice, to `#{existing}` and `#{name}`: set it one way or the other")
      end
      conflicts = [] of String
      conflicts << "a system instruction (preamble)" if present?(body, %w[systemInstruction system_instruction])
      conflicts << "tools" if present?(body, %w[tools])
      conflicts << "a tool choice" if present?(body, %w[toolConfig tool_config])
      unless conflicts.empty?
        declarations = body["tools"]?.try(&.as_a?).try do |tools|
          tools.any? do |tool|
            %w[functionDeclarations function_declarations].any? { |key| tool.as_h?.try(&.[key]?).try(&.as_a?).try(&.empty?) == false }
          end
        end
        caveat = declarations ? " Function declarations in a cache are declarations only: an `Agent` dispatches only tools it advertised, so a cached function tool runs only when you drive `GenerateContent` yourself. Hosted tools such as `codeExecution` are fine to cache." : ""
        raise Crig::EncodeError.request("a Gemini request using cached content `#{name}` also set #{conflicts.join(" and ")}. The cached content owns the system instruction, tools and tool choice of every request that uses it: move them into the cache, or drop the cache handle.#{caveat}")
      end
      body["cachedContent"] = JSON::Any.new(name)
    end
  end
end
