module Crig
  module Observe
    # Where in the pipeline a fact was seen (upstream `observe::Stage`, #2502):
    # the effect bus's sets, the agent runtime's, the handler side and the host.
    enum Stage
      # Before dispatch: a policy held, released or denied an intent.
      Gate
      # The driver took or refused an intent.
      Dispatch
      # Handler-side layer decision on entry or exit.
      Handler
      # The driver landed what a handler produced.
      Collect
      # After the record: a policy replaced an answer.
      Judge
      # The agent runtime: run endings.
      Runtime
      # The application's own policies and state.
      Host

      # The stage's snake-case wire spelling.
      def to_wire : String
        case self
        in Gate     then "gate"
        in Dispatch then "dispatch"
        in Handler  then "handler"
        in Collect  then "collect"
        in Judge    then "judge"
        in Runtime  then "runtime"
        in Host     then "host"
        end
      end

      # The stage a wire spelling names, or nil when this build does not model
      # it.
      def self.parse(name : String) : self?
        case name
        when "gate"     then Gate
        when "dispatch" then Dispatch
        when "handler"  then Handler
        when "collect"  then Collect
        when "judge"    then Judge
        when "runtime"  then Runtime
        when "host"     then Host
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.string(to_wire)
      end

      def self.new(pull : JSON::PullParser) : self
        name = pull.read_string
        parse(name) || raise JSON::ParseException.new(
          "`#{name}` is not an observation stage", pull.location[0], pull.location[1]
        )
      end
    end
  end
end
