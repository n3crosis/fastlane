describe Spaceship::ConnectAPI::AgeRatingDeclaration do
  let(:from_itc) do
    {
      "MZGenre.CARTOON_FANTASY_VIOLENCE" => 0,
      "REALISTIC_VIOLENCE" => 1,
      "HORROR" => 2,
      "UNRESTRICTED_WEB_ACCESS" => 1,
      "datingAndRelationships" => 1,
      "sharedLocation" => 0,
      "socialMedia" => 1,
      "socialMediaAgeRestricted" => 0,
      "koreaAgeRatingOverride" => "TWELVE_PLUS",
      "gracRatingClassificationNumber" => "CC-NP-123456-001",
      "profanityOrCrudeHumor" => "NONE"
    }
  end

  let(:asc_1_2_false_gambling) do
    {
      "gamblingAndContests" => false
    }
  end

  let(:asc_1_2_true_gambling) do
    {
      "gamblingAndContests" => true
    }
  end

  describe "Constants" do
    it "includes Korea age rating overrides added in App Store Connect API 4.5" do
      expect(Spaceship::ConnectAPI::AgeRatingDeclaration::KoreaAgeRating::NONE).to eq("NONE")
      expect(Spaceship::ConnectAPI::AgeRatingDeclaration::KoreaAgeRating::ALL).to eq("ALL")
      expect(Spaceship::ConnectAPI::AgeRatingDeclaration::KoreaAgeRating::TWELVE_PLUS).to eq("TWELVE_PLUS")
      expect(Spaceship::ConnectAPI::AgeRatingDeclaration::KoreaAgeRating::FIFTEEN_PLUS).to eq("FIFTEEN_PLUS")
      expect(Spaceship::ConnectAPI::AgeRatingDeclaration::KoreaAgeRating::NINETEEN_PLUS).to eq("NINETEEN_PLUS")
    end
  end

  describe "Model" do
    it "inflates API 4.5-4.6.1 attributes from an API response" do
      response = Spaceship::ConnectAPI::Response.new(
        body: {
          "data" => {
            "type" => "ageRatingDeclarations",
            "id" => "declaration-id",
            "attributes" => {
              "datingAndRelationships" => true,
              "sharedLocation" => false,
              "koreaAgeRatingOverride" => "ALL",
              "gracRatingClassificationNumber" => "CC-NP-123456-001"
            }
          }
        },
        status: 200
      )

      declaration = response.to_models.first
      expect(declaration).to be_an_instance_of(Spaceship::ConnectAPI::AgeRatingDeclaration)
      expect(declaration.dating_and_relationships).to be(true)
      expect(declaration.shared_location).to be(false)
      expect(declaration.korea_age_rating_override).to eq("ALL")
      expect(declaration.grac_rating_classification_number).to eq("CC-NP-123456-001")
    end

    it "reverse-maps snake_case attributes when updating" do
      declaration = Spaceship::ConnectAPI::AgeRatingDeclaration.new("declaration-id", {})
      client = double("client")

      expect(client).to receive(:patch_age_rating_declaration).with(
        age_rating_declaration_id: "declaration-id",
        attributes: {
          "datingAndRelationships" => false,
          "sharedLocation" => true,
          "koreaAgeRatingOverride" => "TWELVE_PLUS",
          "gracRatingClassificationNumber" => "CC-NP-123456-001"
        }
      )

      declaration.update(
        client: client,
        attributes: {
          dating_and_relationships: false,
          shared_location: true,
          korea_age_rating_override: "TWELVE_PLUS",
          grac_rating_classification_number: "CC-NP-123456-001"
        }
      )
    end
  end

  describe "Helpers" do
    describe "#map_deprecation_if_possible" do
      it "successful migration of gamblingAndContests" do
        hash, messages, errors = Spaceship::ConnectAPI::AgeRatingDeclaration.map_deprecation_if_possible(asc_1_2_false_gambling)

        expect(hash).to eq({
          "gambling" => false,
          "contests" => "NONE"
        })
        expect(messages).to eq([
                                 "Age Rating 'gamblingAndContests' has been deprecated and split into 'gambling' and 'contests'"
                               ])
        expect(errors).to eq([])
      end

      it "unsuccessful migration of gamblingAndContests" do
        hash, messages, errors = Spaceship::ConnectAPI::AgeRatingDeclaration.map_deprecation_if_possible(asc_1_2_true_gambling)

        expect(hash).to eq({
          "gambling" => true,
          "contests" => true
        })
        expect(messages).to eq([
                                 "Age Rating 'gamblingAndContests' has been deprecated and split into 'gambling' and 'contests'"
                               ])
        expect(errors).to eq([
                               "'gamblingAndContests' could not be mapped to 'contests' - 'contests' requires a value of 'NONE', 'INFREQUENT_OR_MILD', or 'FREQUENT_OR_INTENSE'"
                             ])
      end
    end

    it "#map_key_from_itc" do
      keys = from_itc.keys.map do |key|
        Spaceship::ConnectAPI::AgeRatingDeclaration.map_key_from_itc(key)
      end

      expect(keys).to eq([
                           "violenceCartoonOrFantasy",
                           "violenceRealistic",
                           "horrorOrFearThemes",
                           "unrestrictedWebAccess",
                           "datingAndRelationships",
                           "sharedLocation",
                           "socialMedia",
                           "socialMediaAgeRestricted",
                           "koreaAgeRatingOverride",
                           "gracRatingClassificationNumber",
                           "profanityOrCrudeHumor"
                         ])
    end

    it "#map_value_from_itc" do
      values = from_itc.map do |key, value|
        key = Spaceship::ConnectAPI::AgeRatingDeclaration.map_key_from_itc(key)
        Spaceship::ConnectAPI::AgeRatingDeclaration.map_value_from_itc(key, value)
      end

      expect(values).to eq([
                             "NONE",
                             "INFREQUENT_OR_MILD",
                             "FREQUENT_OR_INTENSE",
                             true,
                             true,
                             false,
                             true,
                             false,
                             "TWELVE_PLUS",
                             "CC-NP-123456-001",
                             "NONE"
                           ])
    end
  end
end
