require "../../../spec_helper"

# Upstream `providers/moonshot/tests.rs::an_unlisted_kimi_id_reads_images_by_its_family`.
describe "Moonshot's image rule" do
  it "reads an unlisted kimi id by its family" do
    # Kimi K2 before K2.5 and the `moonshot-v1` text models read no images;
    # later Kimi models and the `moonshot-v1` vision models do.
    {
      "kimi-k2"                         => false,
      "kimi-k2-unlisted-preview"        => false,
      "moonshot-v1-999k"                => false,
      "moonshot-v1-999k-vision-preview" => true,
      "kimi-k9-unlisted"                => true,
    }.each do |model, images|
      Crig::Providers::Moonshot.reads_images?(model).should eq(images), model
    end
  end
end
