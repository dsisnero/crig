require "json"
require "./frame_fields"

module Crig
  module Providers
    module Gemini
      module Interactions
        # The error payload an in-band abort carries.
        struct ErrorEvent
          include JSON::Serializable

          getter code : String
          getter message : String

          def initialize(@code : String, @message : String)
          end
        end

        # One server-sent event of a streamed interaction (upstream
        # `InteractionSseEvent`): the interaction's lifecycle, one step's start,
        # streamed deltas and stop, or the service's in-band abort.
        struct InteractionSseEvent
          enum Kind
            InteractionCreated
            InteractionCompleted
            InteractionStatusUpdate
            StepStart
            StepDelta
            StepStop
            Error
          end

          getter kind : Kind
          getter interaction : Interaction?
          getter event_id : String?
          # Absent for an interaction that is not stored (`store: false`), in
          # which case the wire states the empty string.
          getter interaction_id : String
          getter status : InteractionStatus?
          getter index : Int32?
          getter step : Step?
          getter delta : ContentDelta?
          getter error : ErrorEvent?

          def initialize(
            @kind : Kind,
            @interaction : Interaction? = nil,
            @event_id : String? = nil,
            @interaction_id : String = "",
            @status : InteractionStatus? = nil,
            @index : Int32? = nil,
            @step : Step? = nil,
            @delta : ContentDelta? = nil,
            @error : ErrorEvent? = nil,
          )
          end

          def self.interaction_created(interaction : Interaction, event_id : String? = nil) : self
            new(Kind::InteractionCreated, interaction: interaction, event_id: event_id)
          end

          def self.interaction_completed(interaction : Interaction, event_id : String? = nil) : self
            new(Kind::InteractionCompleted, interaction: interaction, event_id: event_id)
          end

          def self.status_update(status : InteractionStatus, interaction_id : String = "", event_id : String? = nil) : self
            new(Kind::InteractionStatusUpdate, interaction_id: interaction_id, status: status, event_id: event_id)
          end

          def self.step_start(index : Int32, step : Step, event_id : String? = nil) : self
            new(Kind::StepStart, index: index, step: step, event_id: event_id)
          end

          def self.step_delta(index : Int32, delta : ContentDelta, event_id : String? = nil) : self
            new(Kind::StepDelta, index: index, delta: delta, event_id: event_id)
          end

          def self.step_stop(index : Int32, event_id : String? = nil) : self
            new(Kind::StepStop, index: index, event_id: event_id)
          end

          def self.error(error : ErrorEvent, event_id : String? = nil) : self
            new(Kind::Error, error: error, event_id: event_id)
          end

          # The event's `event_type` tag, which is also the `event:` line of the
          # SSE frame it arrived in.
          def event_type : String
            case @kind
            in .interaction_created?       then "interaction.created"
            in .interaction_completed?     then "interaction.completed"
            in .interaction_status_update? then "interaction.status_update"
            in .step_start?                then "step.start"
            in .step_delta?                then "step.delta"
            in .step_stop?                 then "step.stop"
            in .error?                     then "error"
            end
          end

          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field "event_type", event_type
              case @kind
              in .interaction_created?, .interaction_completed?
                json.field "interaction" do
                  @interaction.as(Interaction).to_json(json)
                end
              in .interaction_status_update?
                json.field "interaction_id", @interaction_id
                json.field "status" do
                  @status.as(InteractionStatus).to_json(json)
                end
              in .step_start?
                json.field "index", @index.as(Int32)
                json.field "step" do
                  @step.as(Step).to_json(json)
                end
              in .step_delta?
                json.field "index", @index.as(Int32)
                json.field "delta" do
                  @delta.as(ContentDelta).to_json(json)
                end
              in .step_stop?
                json.field "index", @index.as(Int32)
              in .error?
                json.field "error" do
                  @error.as(ErrorEvent).to_json(json)
                end
              end
              if event_id = @event_id
                json.field "event_id", event_id
              end
            end
          end

          def self.new(pull : JSON::PullParser)
            value = JSON::Any.new(pull)
            object = value.as_h
            event_id = object["event_id"]?.try(&.as_s?)
            case InteractionFrameFields.required_string(object, "event_type")
            when "interaction.created"
              interaction_created(Interaction.from_json(InteractionFrameFields.required_payload(object, "interaction").to_json), event_id)
            when "interaction.completed"
              interaction_completed(Interaction.from_json(InteractionFrameFields.required_payload(object, "interaction").to_json), event_id)
            when "interaction.status_update"
              status_update(
                InteractionStatus.from_json(InteractionFrameFields.required_payload(object, "status").to_json),
                object["interaction_id"]?.try(&.as_s?) || "",
                event_id,
              )
            when "step.start"
              step_start(
                InteractionFrameFields.required_index(object, "index"),
                Step.from_json(InteractionFrameFields.required_payload(object, "step").to_json),
                event_id,
              )
            when "step.delta"
              step_delta(
                InteractionFrameFields.required_index(object, "index"),
                ContentDelta.from_json(InteractionFrameFields.required_payload(object, "delta").to_json),
                event_id,
              )
            when "step.stop"
              step_stop(InteractionFrameFields.required_index(object, "index"), event_id)
            when "error"
              error(ErrorEvent.from_json(InteractionFrameFields.required_payload(object, "error").to_json), event_id)
            else
              # The classifier only hands a known tag here, but a direct decode
              # of an unlisted one must fail rather than invent an event.
              raise JSON::ParseException.new("Unknown Gemini interactions SSE event type", 0, 0)
            end
          end
        end
      end
    end
  end
end
