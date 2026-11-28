require "base64"
require "./history/accepts"
require "./history/place"
require "./history/later_system"
require "./history/pairing"
require "./history/media"
require "./history/request"
require "./history/replay_target"
require "./history/renamed"
require "./history/replay"
require "./history/assistant_replay"
require "./history/media_adapter"
require "./history/message_policy"
require "./history/call_pairer"
require "./history/assistant_adapter"
require "./history/adapter"

module Crig::Completion::History
  NO_RESULT_PROVIDED      = "No result provided"
  USER_IMAGE_OMITTED      = "(image omitted: model does not support images)"
  ASSISTANT_IMAGE_OMITTED = "(image omitted: model does not support images)"
  TOOL_IMAGE_OMITTED      = "(tool image omitted: model does not support images)"
  IMAGE_UNSENDABLE        = "(image omitted: the provider cannot receive it in this form)"
  AUDIO_UNSENDABLE        = "(audio omitted: the provider cannot receive it in this form)"
  VIDEO_UNSENDABLE        = "(video omitted: the provider cannot receive it in this form)"
  DOCUMENT_UNSENDABLE     = "(document omitted: the provider cannot receive it in this form)"
  TOOL_IMAGE_ATTACHED     = "(see attached image)"
  TOOL_IMAGES_HEADING     = "Attached image(s) from tool result:"
  NO_TOOL_OUTPUT          = "(no tool output)"

  def self.adapt(history : Array(Message), target : ReplayTarget) : Array(Message)
    adapt_for(history, target, Request.new)
  end

  def self.adapt_for(history : Array(Message), target : ReplayTarget, request : Request) : Array(Message)
    Adapter.new(target, request).adapt(history)
  end

  def self.raw_tools(request : Crig::Completion::Request::CompletionRequest) : Array(JSON::Any)
    request.additional_params.try(&.as_h?).try(&.["tools"]?).try(&.as_a?) || [] of JSON::Any
  end

  def self.declares_tools?(request : Crig::Completion::Request::CompletionRequest) : Bool
    !request.tools.empty? || !raw_tools(request).empty?
  end

  def self.context_of(request : Crig::Completion::Request::CompletionRequest, target : ReplayTarget, model : String) : Fingerprint
    folds = target.later_system(model).leading?
    system = [] of String
    request.chat_history.each do |message|
      if message.role.system?
        text = message.rag_text || ""
        system << text unless text.strip.empty?
      elsif !folds
        break
      end
    end
    system = [system.join("\n\n")] if folds && system.size > 1
    fields = [JSON::Any.new("context"), JSON.parse(request.tools.sort_by(&.name).to_json), JSON.parse(system.to_json)]
    raw = raw_tools(request)
    fields << JSON::Any.new(raw) unless raw.empty?
    Fingerprint.of(JSON::Any.new(fields))
  end

  def self.set_pointer(item : JSON::Any, pointer : String, value : JSON::Any) : JSON::Any
    keys = pointer.split('/').skip(1)
    return item if keys.empty?
    root = item.as_h? || {} of String => JSON::Any
    fields = root
    keys.each_with_index do |key, index|
      if index == keys.size - 1
        fields[key] = value
      else
        child = fields[key]?.try(&.as_h?) || {} of String => JSON::Any
        fields[key] = JSON::Any.new(child)
        fields = child
      end
    end
    JSON::Any.new(root)
  end
end

require "./history/request_adaptation"

module Crig::Completion
  alias ReplayTarget = History::ReplayTarget
end
