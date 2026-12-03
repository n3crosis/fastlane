describe 'App availability requests' do
  let(:client) { Spaceship::ConnectAPI::Tunes::Client.new(token: double('token', text: 'token', expired?: false, in_house: false)) }
  let(:hostname) { 'https://api.appstoreconnect.apple.com/' }

  def json_response(status, body)
    { status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' } }
  end

  it 'returns the availability record ID instead of the app ID' do
    stub_request(:get, "#{hostname}v1/apps/app-id/appAvailabilityV2").to_return(json_response(
                                                                                  200, { data: { type: 'appAvailabilities', id: 'availability-id', attributes: { availableInNewTerritories: false } } }
    ))
    availability = client.get_app_availability_v2(app_id: 'app-id')
    expect(availability.id).to eq('availability-id')
    expect(availability.available_in_new_territories).to be(false)
  end

  it 'recognizes a missing availability resource when the error wording changes' do
    ["No resource of type 'appAvailabilities' with id 'app-id' was found for this app.",
     "The resource of type 'appAvailabilities' with id 'app-id' was not found.",
     "The appAvailabilities resource for app 'app-id' was not found."].each do |detail|
      error = { code: 'NOT_FOUND', detail: detail }
      stub_request(:get, "#{hostname}v1/apps/app-id/appAvailabilityV2").to_return(json_response(404, { errors: [error] }))
      expect(client.get_app_availability_v2(app_id: 'app-id')).to be_nil
    end
  end

  it 'rejects a not-found error that does not identify the missing availability resource' do
    [nil, "The appAvailabilities resource for app 'other-app-id' was not found.",
     "App not found while reading the appAvailabilities resource for app 'app-id'.",
     "No resource of type 'appAvailabilities' with id 'app-id' could be read because the app was missing.",
     "There is no resource of type 'apps' with id 'app-id' for the requested resource of type 'appAvailabilities' with id 'app-id'"].each do |detail|
      error = { code: 'NOT_FOUND', detail: detail }
      stub_request(:get, "#{hostname}v1/apps/app-id/appAvailabilityV2").to_return(json_response(404, { errors: [error] }))
      expect { client.get_app_availability_v2(app_id: 'app-id') }.to raise_error(Spaceship::UnexpectedResponse, /Could not read app availability/)
    end
  end

  it 'requests storefronts by availability record ID and includes the territory' do
    request = stub_request(:get, "#{hostname}v2/appAvailabilities/availability-id/territoryAvailabilities").
              with(query: { include: 'territory', limit: '200' }).to_return(json_response(200, { data: [] }))
    expect(client.get_app_territory_availabilities(app_availability_id: 'availability-id').to_models).to eq([])
    expect(request).to have_been_requested.once
  end

  it 'does not resend an availability create on a gateway timeout' do
    request = stub_request(:post, "#{hostname}v2/appAvailabilities").to_return(json_response(504, {}))
    expect do
      client.post_app_availability_v2(app_id: 'app-id', territories: { 'USA' => true })
    end.to raise_error(Spaceship::InternalServerError, /504/)
    expect(request).to have_been_requested.once
  end
end
