module Crig::Completion
  # Source offsets retain the provider's document unit; they are not answer spans.
  struct DocumentRange
    enum Unit
      Chars
      Pages
      Blocks
    end

    getter unit : Unit
    getter start : UInt64
    getter end : UInt64

    private def initialize(@unit : Unit, @start : UInt64, @end : UInt64)
    end

    def self.chars(range : Range(UInt64, UInt64)) : self
      new(Unit::Chars, range.begin, range.end)
    end

    def self.pages(range : Range(UInt32, UInt32)) : self
      new(Unit::Pages, range.begin.to_u64, range.end.to_u64)
    end

    def self.blocks(range : Range(UInt32, UInt32)) : self
      new(Unit::Blocks, range.begin.to_u64, range.end.to_u64)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "unit", @unit.to_s.downcase
        json.field "start", @start
        json.field "end", @end
      end
    end

    private def self.read_unit(pull : JSON::PullParser) : Unit
      case pull.read_string
      when "chars"  then Unit::Chars
      when "pages"  then Unit::Pages
      when "blocks" then Unit::Blocks
      else               raise JSON::ParseException.new("unknown document range unit", 0, 0)
      end
    end

    def self.new(pull : JSON::PullParser) : self
      unit = nil.as(Unit?)
      start = nil.as(UInt64?)
      finish = nil.as(UInt64?)
      pull.read_object do |key|
        case key
        when "unit"
          unit = read_unit(pull)
        when "start" then start = pull.read_raw.to_u64
        when "end"   then finish = pull.read_raw.to_u64
        else              pull.skip
        end
      end
      raise JSON::ParseException.new("missing document range fields", 0, 0) unless unit && start && finish
      if !unit.chars? && (start > UInt32::MAX || finish > UInt32::MAX)
        raise JSON::ParseException.new("document range overflow", 0, 0)
      end
      new(unit, start, finish)
    end
  end
end
