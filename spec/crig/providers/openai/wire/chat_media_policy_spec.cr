require "../../../../spec_helper"

private alias MPC = Crig::Completion
private alias MPW = Crig::Providers::OpenAI::Wire
private alias MPRule = Crig::Providers::OpenAI::Wire::Chat::ImagePolicy

private def media_policy_target(
  provider : String,
  quirks : MPW::Chat::Quirks,
  base_url : String = "https://example.invalid/v1",
) : MPW::Chat::ReplayTarget
  MPW::Chat::ReplayTarget.new(chat_wire_config(provider: provider, quirks: quirks, base_url: base_url).chat("model"))
end

private def media_policy_image(url : String = "https://example.invalid/image.png", place : MPC::History::Place = MPC::History::Place::User) : MPC::History::Media
  image = MPC::UserContent.image_url(url).image || raise "image"
  MPC::History::Media.new(image, place)
end

private def media_policy_video(url : String = "https://example.invalid/video.mp4") : MPC::History::Media
  MPC::History::Media.new(MPC::UserContent.video_url(url).video || raise "video")
end

private def media_policy_audio(content : MPC::UserContent) : MPC::History::Media
  MPC::History::Media.new(content.audio || raise "audio")
end

private def media_policy_document(content : MPC::UserContent) : MPC::History::Media
  MPC::History::Media.new(content.document || raise "document")
end

describe "Chat image rule" do
  it "maps each dialect onto the vendor whose catalog and naming rule decide" do
    openai_rule = MPRule.rule("openai").not_nil!
    azure_rule = MPRule.rule("azure.openai").not_nil!
    openai_rule[0].should eq("openai")
    azure_rule[0].should eq("openai")
    %w[gpt-4o-mini o3-mini gpt-4 gpt-4-0613].each do |model|
      azure_rule[1].call(model).should eq(openai_rule[1].call(model)), model
    end
    MPRule.rule("xai").not_nil![0].should eq("xai")
    MPRule.rule("x-ai").not_nil![0].should eq("xai")
    MPRule.rule("cohere").not_nil![0].should eq("cohere")
    MPRule.rule("zai").not_nil![0].should eq("zai")
    MPRule.rule("z-ai").not_nil![0].should eq("zai")
    MPRule.rule("moonshot").not_nil![0].should eq("moonshot")
    MPRule.rule("moonshotai").not_nil![0].should eq("moonshot")
    MPRule.rule("minimax").not_nil![0].should eq("minimax")
    MPRule.rule("xiaomimimo").not_nil![0].should eq("xiaomimimo")
    MPRule.rule("xiaomi").not_nil![0].should eq("xiaomimimo")
    # A vendor the pin has no rule for reads images, and is looked up as itself.
    entry = MPRule.rule("together").not_nil!
    entry[0].should eq("together")
    entry[1].call("any-model").should be_true
    # Text-only wires answer no rule at all.
    MPRule.rule("deepseek").should be_nil
    MPRule.rule("mira").should be_nil
  end

  it "keeps each vendor's pinned naming rule for an unlisted model" do
    cases = {
      "xai"        => {"grok-2" => false, "grok-2-vision-1212" => true, "grok-3" => false, "GROK-3-mini" => false, "grok-code-fast-1" => false, "grok-4" => true},
      "cohere"     => {"command-a-vision-07-2025" => true, "command-r-plus" => false},
      "zai"        => {"glm-4v" => true, "glm-4.5v" => true, "glm-4.6" => false, "glm-5" => false},
      "minimax"    => {"minimax-m2" => false, "MiniMax-M2.1" => false, "minimax-m1" => true},
      "xiaomimimo" => {"mimo-v2-omni" => true, "mimo-v2-flash" => false, "mimo-v2.5-pro" => false, "mimo-v1" => true},
      "mistral"    => {"codestral-latest" => false, "devstral-small" => false, "pixtral-large-latest" => true},
      "groq"       => {"meta-llama/llama-4-scout-17b" => true, "llama-3.3-70b-versatile" => false},
    }
    cases.each do |vendor, models|
      rule = MPRule.rule(vendor).not_nil![1]
      models.each do |model, images|
        rule.call(model).should eq(images), "#{vendor}/#{model}"
      end
    end
  end

  it "lets a gateway's catalog entry decide, then the upstream vendor's rule" do
    # A listed OpenRouter id reads what its own row says.
    MPRule.reads?("openrouter", MPW::Chat::BodyRewrite::OpenRouter, "moonshotai/kimi-k2.6").should be_true
    # An unlisted one falls back to the vendor the id starts with.
    MPRule.reads?("openrouter", MPW::Chat::BodyRewrite::OpenRouter, "xai/grok-2").should be_false
    MPRule.reads?("openrouter", MPW::Chat::BodyRewrite::OpenRouter, "xai/grok-4").should be_true
    # The same id is the gateway's own model on a dialect that is not OpenRouter.
    MPRule.reads?("together", MPW::Chat::BodyRewrite::None, "xai/grok-2").should be_true
  end
end

describe "Chat media policy" do
  it "reads user images where the model rule says so and never in an assistant turn" do
    openai = media_policy_target("openai", MPW::Chat::Quirks.openai)
    openai.accepts("gpt-4o-mini").user_images?.should be_true
    openai.accepts("o3-mini").user_images?.should be_false
    # Azure reads OpenAI's models the same way.
    azure = media_policy_target("azure.openai", MPW::Chat::Quirks.azure)
    azure.accepts("gpt-4o-mini").user_images?.should be_true
    azure.accepts("o3-mini").user_images?.should be_false
    # Text-only wires list no media but text.
    media_policy_target("deepseek", MPW::Chat::Quirks.deepseek).accepts("deepseek-chat").user_images?.should be_false
    # xAI's own rule decides its Grok line.
    xai = media_policy_target("xai", MPW::Chat::Quirks.compatible)
    xai.accepts("grok-2").user_images?.should be_false
    xai.accepts("grok-2-vision-1212").user_images?.should be_true
    # A vendor without a rule reads them, and no Chat dialect reads them in a
    # tool result unless its quirk says so.
    together = media_policy_target("together", MPW::Chat::Quirks.compatible)
    together.accepts("any-model").user_images?.should be_true
    together.accepts("any-model").tool_result_images?.should be_false
    media_policy_target("llamacpp", MPW::Chat::Quirks.llamacpp).accepts("any-model").tool_result_images?.should be_true

    openai.encodes("gpt-4o-mini", media_policy_image).should be_true
    openai.encodes("gpt-4o-mini", media_policy_image(place: MPC::History::Place::Assistant)).should be_false
    media_policy_target("ollama", MPW::Chat::Quirks.compatible).encodes("m", media_policy_image).should be_false
    media_policy_target("ollama", MPW::Chat::Quirks.compatible).encodes("m", media_policy_document(MPC::UserContent.document_text("a"))).should be_true
    together.encodes("m", media_policy_image).should be_true
  end

  it "carries audio as data and refuses it on a text-only wire" do
    audio = media_policy_audio(MPC::UserContent.audio_base64("AAA", MPC::AudioMediaType::WAV))
    media_policy_target("openai", MPW::Chat::Quirks.openai).encodes("m", audio).should be_true
    media_policy_target("deepseek", MPW::Chat::Quirks.deepseek).encodes("m", audio).should be_false
    url = media_policy_audio(MPC::UserContent.audio_url("https://example.invalid/a.wav"))
    media_policy_target("openai", MPW::Chat::Quirks.openai).encodes("m", url).should be_false
  end

  it "sends video everywhere but OpenAI, Azure and Mistral" do
    video = media_policy_video
    media_policy_target("openai", MPW::Chat::Quirks.openai).encodes("m", video).should be_false
    media_policy_target("azure.openai", MPW::Chat::Quirks.azure).encodes("m", video).should be_false
    media_policy_target("mistral", MPW::Chat::Quirks.mistral).encodes("m", video).should be_false
    media_policy_target("xai", MPW::Chat::Quirks.compatible).encodes("m", video).should be_true
    media_policy_target("together", MPW::Chat::Quirks.compatible).encodes("m", video).should be_true
    # DeepSeek and Mira take text content only.
    media_policy_target("deepseek", MPW::Chat::Quirks.deepseek).encodes("m", video).should be_false
    # Typed data needs its media type; raw bytes are never sent.
    typed = MPC::UserContent.video_url("https://example.invalid/v.mp4").video || raise "video"
    untyped = MPC::History::Media.new(MPC::Video.new(typed.data))
    media_policy_target("xai", MPW::Chat::Quirks.compatible).encodes("m", untyped).should be_true
    base64 = MPC::History::Media.new(MPC::Video.new(MPC::DocumentSourceKind.base64("AAA")))
    media_policy_target("xai", MPW::Chat::Quirks.compatible).encodes("m", base64).should be_false
    typed_base64 = MPC::History::Media.new(MPC::Video.new(MPC::DocumentSourceKind.base64("AAA"), MPC::VideoMediaType::MP4))
    media_policy_target("xai", MPW::Chat::Quirks.compatible).encodes("m", typed_base64).should be_true
  end

  it "sends a document as text, data, a fetchable URL or a file id by dialect" do
    openai = media_policy_target("openai", MPW::Chat::Quirks.openai)
    openai.encodes("m", media_policy_document(MPC::UserContent.document_text("plain"))).should be_true
    openai.encodes("m", media_policy_document(MPC::UserContent.document_text("pdf", MPC::DocumentMediaType::PDF))).should be_false
    openai.encodes("m", media_policy_document(MPC::UserContent.document_base64("AAA", MPC::DocumentMediaType::PDF))).should be_true
    openai.encodes("m", media_policy_document(MPC::UserContent.document_base64("AAA", MPC::DocumentMediaType::CSV))).should be_false
    openai.encodes("m", media_policy_document(MPC::UserContent.document_file_id("file-1"))).should be_true
    openai.encodes("m", media_policy_document(MPC::UserContent.document_url("https://example.invalid/d.pdf", MPC::DocumentMediaType::PDF))).should be_false
    openai.encodes("m", media_policy_document(MPC::UserContent.document_raw(Bytes[1], MPC::DocumentMediaType::PDF))).should be_false

    # A gateway fetches the PDF itself, and takes no file ids.
    openrouter = media_policy_target("openrouter", MPW::Chat::Quirks.openrouter)
    openrouter.encodes("m", media_policy_document(MPC::UserContent.document_url("https://example.invalid/d.pdf", MPC::DocumentMediaType::PDF))).should be_true
    openrouter.encodes("m", media_policy_document(MPC::UserContent.document_file_id("file-1"))).should be_false

    # Cohere and Ollama read images and text, and no other media.
    cohere = media_policy_target("cohere", MPW::Chat::Quirks.compatible)
    cohere.encodes("m", media_policy_document(MPC::UserContent.document_base64("AAA", MPC::DocumentMediaType::PDF))).should be_false
    cohere.encodes("m", media_policy_image).should be_true
  end
end
