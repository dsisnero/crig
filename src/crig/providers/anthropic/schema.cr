require "./strict_schema_root"

module Crig::Providers::Anthropic
  def self.sanitize_schema(schema : JSON::Any) : JSON::Any
    sanitize_schema_value(schema)
  end

  # Anthropic strict tool inputs retain declared optional properties, unlike
  # structured output schemas where every property becomes required. The
  # constrained decoder accepts a smaller JSON Schema subset, so unsupported
  # validation keywords are retained as description guidance.
  def self.sanitize_strict_tool_schema(schema : JSON::Any) : JSON::Any
    transform_strict_tool_schema(StrictSchemaRoot.normalize(schema))
  end

  # ameba:disable Metrics/CyclomaticComplexity
  private def self.transform_strict_tool_schema(schema : JSON::Any) : JSON::Any
    source = schema.as_h?
    return schema unless source

    source = source.dup
    strict = {} of String => JSON::Any

    {"$defs", "definitions"}.each do |key|
      definitions = source.delete(key)
      next unless definitions
      if entries = definitions.as_h?
        strict[key] = JSON::Any.new(entries.transform_values { |value| transform_strict_tool_schema(value) })
      else
        source[key] = definitions
      end
    end

    if reference = source.delete("$ref")
      strict["$ref"] = reference
      return JSON.parse(strict.to_json)
    end

    schema_type = source.delete("type")
    has_properties = source.has_key?("properties")
    kinds = schema_type.try(&.as_a?).try(&.compact_map(&.as_s?)) || [schema_type.try(&.as_s?)].compact
    is_object = kinds.includes?("object") || has_properties
    is_string = kinds.includes?("string")
    is_array = kinds.includes?("array")
    any_of = source.delete("anyOf").try(&.as_a?)
    one_of = source.delete("oneOf").try(&.as_a?)
    all_of = source.delete("allOf").try(&.as_a?)
    if variants = any_of || one_of
      strict["anyOf"] = JSON::Any.new(variants.map { |item| transform_strict_tool_schema(item) })
    elsif variants = all_of
      strict["allOf"] = JSON::Any.new(variants.map { |item| transform_strict_tool_schema(item) })
    elsif schema_type
      strict["type"] = schema_type
    end
    strict["type"] = JSON::Any.new("object") if has_properties && schema_type.nil?

    if values = source.delete("enum").try(&.as_a?)
      strict["enum"] = JSON::Any.new(values)
    end
    if constant = source.delete("const")
      strict["const"] = constant
    end
    if title = source.delete("title").try(&.as_s?)
      strict["title"] = JSON::Any.new(title)
    end
    description = source.delete("description").try(&.as_s?)

    if is_object
      properties = source.delete("properties")
      strict["properties"] = if entries = properties.try(&.as_h?)
                               JSON::Any.new(entries.transform_values { |value| transform_strict_tool_schema(value) })
                             else
                               JSON::Any.new({} of String => JSON::Any)
                             end
      source.delete("additionalProperties")
      strict["additionalProperties"] = JSON::Any.new(false)
      required = source.delete("required")
      strict["required"] = required if required && required.as_a?
    end

    if is_string
      format = source.delete("format")
      if format.try(&.as_s?).try { |value| {"date-time", "time", "date", "duration", "email", "hostname", "uri", "ipv4", "ipv6", "uuid"}.includes?(value) }
        strict["format"] = format if format
      elsif format
        source["format"] = format
      end
    end

    if is_array
      items = source.delete("items")
      strict["items"] = transform_strict_tool_schema(items) if items
      if minimum = source.delete("minItems")
        if {0_i64, 1_i64}.includes?(minimum.as_i64?)
          strict["minItems"] = minimum
        else
          source["minItems"] = minimum
        end
      end
    end

    if source.empty?
      strict["description"] = JSON::Any.new(description) if description
    else
      hints = source.map { |key, value| "#{key}: #{value.as_s? || value.to_json}" }.join(", ")
      suffix = "{#{hints}}"
      strict["description"] = JSON::Any.new(description ? "#{description}\n\n#{suffix}" : suffix)
    end

    JSON.parse(strict.to_json)
  end

  # ameba:enable Metrics/CyclomaticComplexity

  private def self.sanitize_schema_value(schema : JSON::Any) : JSON::Any
    object = schema.as_h?
    return schema unless object

    sanitized = object.dup
    ensure_object_restrictions!(sanitized)
    remove_numeric_constraints!(sanitized)
    sanitize_defs!(sanitized)
    sanitize_properties!(sanitized)
    sanitize_items!(sanitized)
    sanitize_variants!(sanitized)
    JSON.parse(sanitized.to_json)
  end

  private def self.ensure_object_restrictions!(schema : Hash(String, JSON::Any)) : Nil
    is_object_schema = schema["type"]?.try(&.as_s?) == "object" || schema.has_key?("properties")
    if is_object_schema && !schema.has_key?("additionalProperties")
      schema["additionalProperties"] = JSON::Any.new(false)
    end

    properties = schema["properties"]?.try(&.as_h?)
    return unless properties

    required = properties.keys.map { |key| JSON::Any.new(key) }
    schema["required"] = JSON::Any.new(required)
  end

  private def self.remove_numeric_constraints!(schema : Hash(String, JSON::Any)) : Nil
    type = schema["type"]?.try(&.as_s?)
    return unless {"integer", "number"}.includes?(type)

    {"minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum", "multipleOf"}.each do |key|
      schema.delete(key)
    end
  end

  private def self.sanitize_defs!(schema : Hash(String, JSON::Any)) : Nil
    defs = schema["$defs"]?.try(&.as_h?)
    return unless defs

    defs.each do |key, value|
      defs[key] = sanitize_schema_value(value)
    end
  end

  private def self.sanitize_properties!(schema : Hash(String, JSON::Any)) : Nil
    properties = schema["properties"]?.try(&.as_h?)
    return unless properties

    properties.each do |key, value|
      properties[key] = sanitize_schema_value(value)
    end
  end

  private def self.sanitize_items!(schema : Hash(String, JSON::Any)) : Nil
    items = schema["items"]?
    return unless items

    schema["items"] = sanitize_schema_value(items)
  end

  private def self.sanitize_variants!(schema : Hash(String, JSON::Any)) : Nil
    {"anyOf", "oneOf", "allOf"}.each do |key|
      variants = schema[key]?.try(&.as_a?)
      next unless variants

      schema[key] = JSON::Any.new(variants.map { |variant| sanitize_schema_value(variant) })
    end
  end
end
