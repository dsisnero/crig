module Crig::Providers::Gemini::Interactions
  struct InteractionStatus
    enum Kind
      InProgress
      RequiresAction
      Incomplete
      BudgetExceeded
      Completed
      Failed
      Cancelled
      Unknown
    end

    getter kind : Kind
    # The provider's own spelling when the status is one this build does not
    # name (upstream's `Unknown(String)`), else nil. A reply that reports a
    # status ahead of this port still reads, and still says what it said.
    getter raw : String?

    def initialize(@kind : Kind, @raw : String? = nil)
    end

    def self.completed : self
      new(Kind::Completed)
    end

    def self.in_progress : self
      new(Kind::InProgress)
    end

    def self.from_wire(value : String) : self
      kind = case value
             when "in_progress"     then Kind::InProgress
             when "requires_action" then Kind::RequiresAction
             when "incomplete"      then Kind::Incomplete
             when "budget_exceeded" then Kind::BudgetExceeded
             when "completed"       then Kind::Completed
             when "failed"          then Kind::Failed
             when "cancelled"       then Kind::Cancelled
             else                        Kind::Unknown
             end
      new(kind, kind.unknown? ? value : nil)
    end

    # False only for `in_progress` (upstream `!matches!(self, InProgress)`):
    # `requires_action` needs caller-supplied tool results rather than more
    # polling, and an unrecognized status should stop a poll loop and be
    # handled explicitly rather than spin on it.
    # ameba:disable Naming/PredicateName
    def is_terminal : Bool
      !@kind.in_progress?
    end

    # ameba:enable Naming/PredicateName

    # The spelling the provider uses on the wire.
    def to_wire : String
      @raw || @kind.to_s.underscore
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(to_wire)
    end

    def self.new(pull : JSON::PullParser)
      from_wire(pull.read_string)
    end
  end
end
