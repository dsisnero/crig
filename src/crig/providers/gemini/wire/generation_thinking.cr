module Crig::Providers::Gemini::Wire
  # Catalog facts first, then the pinned revision/preview and family fallbacks.
  struct GenerationThinking
    getter levels : Array(Crig::Completion::Options::Effort)?
    getter budget : Range(Int32, Int32)?
    getter? can_disable : Bool
    getter? absent : Bool
    alias E = Crig::Completion::Options::Effort

    def initialize(@levels : Array(E)? = nil, @budget : Range(Int32, Int32)? = nil, @can_disable = false, @absent = false)
    end

    def self.of(model : String) : self
      model = model.downcase.lchop("models/")
      row = Crig::Catalog::Catalog.lookup(Gemini::PROVIDER_NAME, model)
      row ||= versioned(model).try { |base| Crig::Catalog::Catalog.lookup(Gemini::PROVIDER_NAME, base) }
      if row
        support = row.reasoning
        return new(absent: true) unless support.supported?
        if support.levels.empty? && (budget = support.budget)
          return new(budget: budget, can_disable: support.can_disable?)
        end
        return new(levels: support.levels, can_disable: support.can_disable?)
      end
      named(model)
    end

    private def self.versioned(model : String) : String?
      base, _, revision = model.rpartition('-')
      return base if revision.size == 3 && revision.each_char.all?(&.ascii_number?)
      %w[-preview -exp].each do |tag|
        if at = model.index(tag)
          return model[...at] if at > 0
        end
      end
      nil
    end

    private def self.named(model : String) : self
      low = [E::Low, E::Medium, E::High]
      minimal = [E::Minimal] + low
      [{"gemini-3.8-flash", low}, {"gemini-3.7-flash", low}, {"gemini-3.6-flash", minimal}, {"gemini-3.5-flash-lite", minimal}, {"gemini-3.5-flash", minimal}, {"gemini-3.1-pro", low}, {"gemini-3.1-flash-lite", minimal}, {"gemini-3-flash-preview", minimal}, {"gemini-3-pro-preview", [E::Low, E::High]}, {"gemini-3-pro", [E::Low, E::High]}].each do |(prefix, levels)|
        return new(levels: levels) if model.starts_with?(prefix)
      end
      [{"gemini-2.5-flash-lite", 512..24_576, true}, {"gemini-2.5-flash", 0..24_576, true}, {"gemini-2.5-pro", 128..32_768, false}].each do |(prefix, budget, off)|
        return new(budget: budget, can_disable: off) if model.starts_with?(prefix)
      end
      major = GenerateContentReplayTarget.major(model)
      new(absent: (major.try { |value| value < 2 } || false) || model.starts_with?("gemini-2.0"))
    end
  end
end
