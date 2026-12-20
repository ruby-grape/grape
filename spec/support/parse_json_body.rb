# frozen_string_literal: true

# Rack::MockResponse, rack-test's +last_response+, has no reader for a JSON
# body like the +parsed_body+ of Rails' request specs. With one,
# +have_attributes+ checks a status and a JSON body in one expectation, and a
# wrong status still shows the body that explains it:
#
#   expect(last_response).to have_attributes(status: 201, parse_json_body: { 'id' => 1 })
#
# Options go to JSON.parse, as in +parse_json_body(symbolize_names: true)+.
module ParseJsonBody
  def parse_json_body(**)
    JSON.parse(body, **)
  end
end
