module Crig
  # The pinned one call identity: the provider's id, or a rig-issued one when
  # the provider sent none.
  def self.spec_call_id(provider : String?) : Completion::CallId
    provider ? Completion::CallId.from_wire(provider) : Completion::CallId.from_wire("")
  end

  # One rig-issued identity per transcription key, so a call and the results
  # answering it in a spec share the identity they would share at runtime.
  SPEC_LOCAL_CALL_IDS = {} of String => Completion::CallId

  def self.spec_local_call_id(key : String) : Completion::CallId
    SPEC_LOCAL_CALL_IDS[key] ||= Completion::CallId.from_wire("")
  end
end
