require "../../spec_helper"

# Every provider configuration reads its environment through
# `Crig::Client.env_required`/`env_optional` (upstream `client/env.rs`), so a
# variable that is *present but not valid Unicode* is the structured refusal
# rather than a credential silently sent as mojibake or an optional setting
# silently ignored.
private def invalid_unicode : String
  String.new(Bytes[0x66_u8, 0xff_u8, 0xfe_u8, 0x66_u8])
end

private def with_env_pair(name : String, value : String, &)
  previous = ENV[name]?
  ENV[name] = value
  yield
ensure
  if previous
    ENV[name] = previous
  else
    ENV.delete(name)
  end
end

describe "provider configurations read the environment through the client" do
  it "refuses a required credential that is not valid Unicode" do
    with_env_pair("JEV_TOKEN", invalid_unicode) do
      error = expect_raises(Crig::Client::ProviderClientError) do
        Crig::Providers::Typesafeai::JevConfig.from_env
      end

      error.kind.environment_variable?.should be_true
      error.var_name.should eq("JEV_TOKEN")
      error.message.to_s.should contain("not valid Unicode")
    end
  end

  it "refuses an optional base URL that is not valid Unicode" do
    with_env_pair("MINIMAX_API_KEY", "key-abc") do
      with_env_pair("MINIMAX_API_BASE", invalid_unicode) do
        error = expect_raises(Crig::Client::ProviderClientError) do
          Crig::Providers::MiniMax::Client.from_env
        end

        error.kind.environment_variable?.should be_true
        error.var_name.should eq("MINIMAX_API_BASE")
      end
    end
  end

  it "refuses a dialect's credential variable when the bytes are not Unicode" do
    with_env_pair("OPENAI_API_KEY", invalid_unicode) do
      error = expect_raises(Crig::Client::ProviderClientError) do
        Crig::Providers::OpenAI::OpenAIConfig.from_env
      end

      error.var_name.should eq("OPENAI_API_KEY")
    end
  end

  it "still reads a valid value, and an absent optional one as nil" do
    with_env_pair("JEV_TOKEN", "token-abc") do
      Crig::Providers::Typesafeai::JevConfig.from_env.token.expose.should eq("token-abc")
    end

    previous = ENV["MINIMAX_API_BASE"]?
    ENV.delete("MINIMAX_API_BASE")
    begin
      Crig::Client.env_optional("MINIMAX_API_BASE").should be_nil
    ensure
      ENV["MINIMAX_API_BASE"] = previous if previous
    end
  end
end
