describe Unpoly::Rails::Controller, type: :request do

  let(:line_break_error) { 'unpoly-rails: Ignoring line break in X-Up header or _up param' }
  let(:non_string_error) { 'unpoly-rails: Ignoring non-string value in _up param' }

  def controller_eval(headers: {}, params: {}, &expression)
    BindingTestController.next_eval_proc = expression
    get '/binding_test/eval', params: params, headers: headers
    if (error = controller.eval_error)
      raise error
    else
      controller.eval_result
    end
  end

  matcher :match_json do |expected|
    match do |actual_json|
      # Convert to JSON to stringify keys in arrays
      expected = expected.to_json unless expected.is_a?(String)
      expected_parsed = JSON.parse(expected)
      expect(actual_json).to be_a(String)
      actual_parsed = JSON.parse(actual_json)
      expect(actual_parsed).to eq(expected_parsed)
    end
  end

  matcher :expose_helper_method do |helper_name|
    match do |controller_class|
      # The helper_method macro defines a method for the controller._helpers module.
      # This module is eventually included in views.
      # https://github.com/rails/rails/blob/157920aead96865e3135f496c09ace607d5620dc/actionpack/lib/abstract_controller/helpers.rb#L60
      helper_module = controller_class._helpers
      view_like_klass = Class.new { include helper_module }
      view_like = view_like_klass.new
      expect(view_like).to respond_to(helper_name)
    end
  end

  matcher :vary_exactly_by do |*expected_vary_headers|
    match do |response|
      actual_headers = actual_vary_headers(response)
      expect(actual_headers).to match_array(expected_vary_headers)
    end

    failure_message do |response|
      actual_headers = actual_vary_headers(response)
      "expected response to vary by headers #{expected_vary_headers.to_sentence}, but it varied by #{actual_headers.to_sentence}"
    end

    private

    def actual_vary_headers(response)
      response.headers['Vary'].split(/\s*,\s*/)
    end
  end

  shared_examples_for 'time field' do |reader:, header:, param:|
    it "returns the value of the #{header} request header, parsed from epoch seconds to a Time object" do
      result = controller_eval(headers: { header => '1608714891' }, &reader)
      expect(result).to eq(Time.at(1608714891))
    end

    it "returns nil if no #{header} request header is set" do
      result = controller_eval(&reader)
      expect(result).to be_nil
    end

    it "returns nil and logs an error if a #{param} param has a nested value" do
      allow(Rails.logger).to receive(:error).and_call_original
      result = controller_eval(params: { param => { 'foo' => '1608714891' } }, &reader)
      expect(result).to be_nil
      expect(Rails.logger).to have_received(:error).with(non_string_error).at_least(:once)
    end
  end

  shared_examples_for 'single-line string field' do |reader:, header:, param:|
    it "returns the value of the #{header} request header" do
      result = controller_eval(headers: { header => 'header value' }, &reader)
      expect(result).to eq('header value')
    end

    it "returns nil if no #{header} request header is set" do
      result = controller_eval(&reader)
      expect(result).to be_nil
    end

    it "returns the value of a #{param} param" do
      result = controller_eval(params: { param => 'param value' }, &reader)
      expect(result).to eq('param value')
    end

    it "returns nil and logs an error if the #{header} request header contains a line break" do
      allow(Rails.logger).to receive(:error).and_call_original
      result = controller_eval(headers: { header => "header\nvalue" }, &reader)
      expect(result).to be_nil
      expect(Rails.logger).to have_received(:error).with(line_break_error).at_least(:once)
    end

    it "returns nil and logs an error if the #{header} request header contains a line break and invalid UTF-8" do
      allow(Rails.logger).to receive(:error).and_call_original
      result = controller_eval(headers: { header => "header\xFF\nvalue".dup.force_encoding('UTF-8') }, &reader)
      expect(result).to be_nil
      expect(Rails.logger).to have_received(:error).with(line_break_error).at_least(:once)
    end

    it "returns nil and logs an error if a #{param} param contains a CR" do
      allow(Rails.logger).to receive(:error).and_call_original
      result = controller_eval(params: { param => "param\rvalue" }, &reader)
      expect(result).to be_nil
      expect(Rails.logger).to have_received(:error).with(line_break_error).at_least(:once)
    end

    it "returns nil and logs an error if a #{param} param contains an LF" do
      allow(Rails.logger).to receive(:error).and_call_original
      result = controller_eval(params: { param => "param\nvalue" }, &reader)
      expect(result).to be_nil
      expect(Rails.logger).to have_received(:error).with(line_break_error).at_least(:once)
    end

    it "returns nil and logs an error if a #{param} param has a nested value" do
      allow(Rails.logger).to receive(:error).and_call_original
      result = controller_eval(params: { param => ['param value'] }, &reader)
      expect(result).to be_nil
      expect(Rails.logger).to have_received(:error).with(non_string_error).at_least(:once)
    end
  end

  shared_examples_for 'echoed _up param' do |param:, header:, value:|
    it "echoes a #{param} param in an #{header} response header" do
      get '/binding_test/text', params: { param => value }
      expect(response.headers[header]).to eq(value)
    end

    it "ignores a #{param} param with a CR in the query string and logs an error" do
      allow(Rails.logger).to receive(:error).and_call_original
      get '/binding_test/text', params: { param => "#{value}\r#{value}" }
      expect(response.headers[header]).to be_nil
      expect(Rails.logger).to have_received(:error).with(line_break_error).at_least(:once)
    end

    it "ignores a #{param} param with an LF in the request body and logs an error" do
      allow(Rails.logger).to receive(:error).and_call_original
      put '/binding_test/text', params: { param => "#{value}\n#{value}" }
      expect(response.headers[header]).to be_nil
      expect(Rails.logger).to have_received(:error).with(line_break_error).at_least(:once)
    end

    it "ignores a nested #{param} param and logs an error" do
      allow(Rails.logger).to receive(:error).and_call_original
      get '/binding_test/text', params: { param => [value] }
      expect(response.headers[header]).to be_nil
      expect(Rails.logger).to have_received(:error).with(non_string_error).at_least(:once)
    end
  end

  shared_examples_for 'separated values field' do |reader:, header:, param:|
    it "returns a space-separated list of values from the #{header} request header" do
      result = controller_eval(headers: { header => 'foo bar' }, &reader)
      expect(result).to eq ['foo', 'bar']
    end

    it "returns nil if no #{header} request header is set" do
      result = controller_eval(&reader)
      expect(result).to be_nil
    end

    it "returns nil and logs an error if a #{param} param has a nested value" do
      allow(Rails.logger).to receive(:error).and_call_original
      result = controller_eval(params: { param => { 'foo' => 'bar' } }, &reader)
      expect(result).to be_nil
      expect(Rails.logger).to have_received(:error).with(non_string_error).at_least(:once)
    end
  end

  shared_examples_for 'hash field' do |reader:, header:|
    it "returns value of the #{header} request header, parsed as JSON" do
      result = controller_eval(headers: { header => '{ "foo": "bar" }'}, &reader)
      expect(result).to respond_to(:[])
      expect(result['foo']).to eq('bar')
    end

    it "allows to access the hash with symbol keys instead of string keys" do
      result = controller_eval(headers: { header => '{ "foo": "bar" }'}, &reader)
      expect(result[:foo]).to eq('bar')
    end

    it "returns an empty hash if no #{header} request header is set" do
      result = controller_eval(&reader)
      expect(result.to_h).to eq({})
    end

    it "returns an empty hash if the #{header} request header is invalid JSON" do
      result = controller_eval(headers: { header => 'invalid-json'}, &reader)
      expect(result.to_h).to eq({})
    end

    it "returns an empty hash if the #{header} request header is valid JSON, but not an object" do
      result = controller_eval(headers: { header => '"somesnippet"' }, &reader)
      expect(result.to_h).to eq({})
    end

  end

  describe 'up?' do

    it 'is available as a helper method' do
      expect(BindingTestController).to expose_helper_method(:up?)
    end

    it 'returns true if the request has an X-Up-Target header' do
      result = controller_eval(headers: { 'X-Up-Target' => 'body' }) do
        up?
      end
      expect(result).to eq(true)
    end

    it 'returns false if the request has no X-Up-Target header' do
      result = controller_eval do
        up?
      end
      expect(result).to eq(false)
    end

  end

  describe 'up' do

    it 'is available as a helper method' do
      expect(BindingTestController).to expose_helper_method(:up?)
    end

  end

  describe 'up.version' do

    it_behaves_like 'single-line string field',
      header: 'X-Up-Version',
      param: '_up_version',
      reader: -> { up.version }

  end

  describe 'up.target' do

    it_behaves_like 'single-line string field',
      header: 'X-Up-Target',
      param: '_up_target',
      reader: -> { up.target }

    it_behaves_like 'echoed _up param',
      param: '_up_target',
      header: 'X-Up-Target',
      value: '.foo'

  end

  describe 'up.target=' do

    it 'sends the given target as an X-Up-Target response header' do
      controller_eval(headers: { 'X-Up-Target': '.client' }) do
        up.target = '.server'
      end

      expect(response.headers['X-Up-Target']).to eq('.server')
    end

    it "sends no X-Up-Target header if the target wasn't changed (the client might have something more generic like :main)" do
      controller_eval(headers: { 'X-Up-Target': '.client' }) do
      end

      expect(response.headers['X-Up-Target']).to be_blank
    end

    it 'sends no X-Up-Target header if the target was set to the existing value from the request' do
      controller_eval(headers: { 'X-Up-Target': '.client' }) do
        up.target = '.client'
      end

      expect(response.headers['X-Up-Target']).to be_blank
    end

    it 'returns the given target in subsequent calls to up.target' do
      result = controller_eval(headers: { 'X-Up-Target': '.client' }) do
        up.target = '.server'
        up.target
      end

      expect(result).to eq('.server')
    end

    it 'returns the given target in subsequent calls to up.fail_target' do
      result = controller_eval(headers: { 'X-Up-Target': '.client' }) do
        up.target = '.server'
        up.fail_target
      end

      expect(result).to eq('.server')
    end

    it 'raises an ArgumentError when writing the response if the given target contains a line break' do
      expect do
        controller_eval do
          up.target = ".foo\n.bar"
        end
      end.to raise_error(ArgumentError, /X-Up-Target must not contain a line break/)
    end

    it 'raises an ArgumentError when redirecting if the given target contains a line break' do
      expect do
        controller_eval(headers: { 'X-Up-Version' => '3.0.0' }) do
          up.target = ".foo\n.bar"
          redirect_to '/binding_test/text'
        end
      end.to raise_error(ArgumentError, /X-Up-Target must not contain a line break/)
    end

  end

  describe 'up.render_nothing' do

    it 'renders an empty response' do
      controller_eval do
        up.render_nothing(deprecation: false)
      end

      expect(response.body).to be_blank
    end

    it 'sets an X-Up-Target: :none header to prevent matching errors on the client' do
      controller_eval do
        up.render_nothing(deprecation: false)
      end

      expect(response.headers['X-Up-Target']).to eq(':none')
    end

    it 'responds with a 204 No Content status' do
      controller_eval do
        up.render_nothing(deprecation: false)
      end

      expect(response.status).to eq(204)
    end

  end

  describe 'up.fail_target=' do

    it 'is not defined, as the target provided through up.target=() is used for all render cases' do
      expect do
        controller_eval(headers: { 'X-Up-Target': '.client' }) do
          up.fail_target = '.server'
        end
      end.to raise_error(NoMethodError)

    end

  end

  describe 'up.fail_target' do

    it_behaves_like 'single-line string field',
      header: 'X-Up-Fail-Target',
      param: '_up_fail_target',
      reader: -> { up.fail_target }

  end

  describe 'up.target?' do

    it 'returns true if the tested CSS selector is requested via Unpoly' do
      result = controller_eval(headers: { 'X-Up-Target': '.foo' }) do
        up.target?('.foo')
      end
      expect(result).to eq(true)
    end

    it 'returns false if Unpoly is requesting another CSS selector' do
      result = controller_eval(headers: { 'X-Up-Target': '.bar' }) do
        up.target?('.foo')
      end
      expect(result).to eq(false)
    end

    it 'returns true if the request is not an Unpoly request' do
      result = controller_eval do
        up.target?('.foo')
      end
      expect(result).to eq(true)
    end

    it 'returns true if the request is an Unpoly request, but does not reveal a target for better cacheability' do
      result = controller_eval(headers: { 'X-Up-Version': '1.0.0' }) do
        up.target?('.foo')
      end
      expect(result).to eq(true)
    end

    it 'returns true if testing a custom selector, and Unpoly requests "body"' do
      result = controller_eval(headers: { 'X-Up-Target': 'body' }) do
        up.target?('foo')
      end
      expect(result).to eq(true)
    end

    it 'returns true if testing a custom selector, and Unpoly requests "html"' do
      result = controller_eval(headers: { 'X-Up-Target': 'html' }) do
        up.target?('foo')
      end
      expect(result).to eq(true)
    end

    it 'returns true if testing "body", and Unpoly requests "html"' do
      result = controller_eval(headers: { 'X-Up-Target': 'html' }) do
        up.target?('body')
      end
      expect(result).to eq(true)
    end

    it 'returns true if testing "head", and Unpoly requests "html"' do
      result = controller_eval( headers: { 'X-Up-Target': 'html' }) do
        up.target?('head')
      end
      expect(result).to eq(true)
    end

    it 'returns false if the tested CSS selector is "head" but Unpoly requests "body"' do
      result = controller_eval(headers: { 'X-Up-Target': 'body' }) do
        up.target?('head')
      end
      expect(result).to eq(false)
    end

    it 'returns false if the tested CSS selector is "title" but Unpoly requests "body"' do
      result = controller_eval(headers: { 'X-Up-Target': 'body' }) do
        up.target?('title')
      end
      expect(result).to eq(false)
    end

    it 'returns false if the tested CSS selector is "meta" but Unpoly requests "body"' do
      result = controller_eval(headers: { 'X-Up-Target': 'body' }) do
        up.target?('meta')
      end
      expect(result).to eq(false)
    end

    it 'returns true if the tested CSS selector is "head", and Unpoly requests "html"' do
      result = controller_eval(headers: { 'X-Up-Target': 'html' }) do
        up.target?('head')
      end
      expect(result).to eq(true)
    end

    it 'returns true if the tested CSS selector is "title", Unpoly requests "html"' do
      result = controller_eval(headers: { 'X-Up-Target': 'html' }) do
        up.target?('title')
      end
      expect(result).to eq(true)
    end

    it 'returns true if the tested CSS selector is "meta", and Unpoly requests "html"' do
      result = controller_eval(headers: { 'X-Up-Target': 'html' }) do
        up.target?('meta')
      end
      expect(result).to eq(true)
    end

    it 'returns true if the tested CSS selector is included in a comma-separated group of requested selectors' do
      result = controller_eval(headers: { 'X-Up-Target': '.foo, .bar, .baz' }) do
        up.target?('.bar')
      end
      expect(result).to eq(true)
    end

    it 'returns true if the tested CSS selector is optionally requested (:maybe suffix)' do
      result = controller_eval(headers: { 'X-Up-Target': '.foo, .bar:maybe, .baz' }) do
        up.target?('.bar')
      end
      expect(result).to eq(true)
    end

  end

  describe 'up.fail_target?' do

    it 'returns false if the tested CSS selector only matches the X-Up-Target header' do
      result = controller_eval(headers: { 'X-Up-Target': '.foo', 'X-Up-Fail-Target': '.bar' }) do
        up.fail_target?('.foo')
      end
      expect(result).to eq(false)
    end

    it 'returns true if the tested CSS selector matches the X-Up-Fail-Target header' do
      result = controller_eval(headers: { 'X-Up-Target': '.foo', 'X-Up-Fail-Target': '.bar' }) do
        up.fail_target?('.bar')
      end
      expect(result).to eq(true)
    end

    it 'returns true if the request is not an Unpoly request' do
      result = controller_eval do
        up.fail_target?('.foo')
      end
      expect(result).to eq(true)
    end

    it 'returns true if the request is an Unpoly request, but does not reveal a target for better cacheability' do
      result = controller_eval(headers: { 'X-Up-Version': '1.0.0' }) do
        up.fail_target?('.foo')
      end
      expect(result).to eq(true)
    end

  end

  describe 'up.any_target?' do

    let :headers do
      { 'X-Up-Target' => '.success',
        'X-Up-Fail-Target' => '.failure' }
    end

    it 'returns true if the tested CSS selector is the target for a successful response' do
      result = controller_eval(headers: headers) do
        up.any_target?('.success')
      end
      expect(result).to be(true)
    end

    it 'returns true if the tested CSS selector is the target for a failed response' do
      result = controller_eval(headers: headers) do
        up.any_target?('.failure')
      end
      expect(result).to eq(true)
    end

    it 'returns false if the tested CSS selector is a target for neither successful nor failed response' do
      result = controller_eval(headers: headers) do
        up.any_target?('.other')
      end
      expect(result).to eq(false)
    end

  end

  describe 'up.validate?' do

    it 'returns true the request is an Unpoly validation call' do
      result = controller_eval(headers: { 'X-Up-Validate' => 'user[email]' }) do
        up.validate?
      end
      expect(result).to eq(true)
    end

    it 'returns true the request is an Unpoly validation call for multiple field names' do
      result = controller_eval(headers: { 'X-Up-Validate' => 'user[email] user[password]' }) do
        up.validate?
      end
      expect(result).to eq(true)
    end

    it 'returns true the request is an Unpoly validation call for unknown field names' do
      result = controller_eval(headers: { 'X-Up-Validate' => ':unknown' }) do
        up.validate?
      end
      expect(result).to eq(true)
    end

    it 'returns false if the request is not an Unpoly validation call' do
      result = controller_eval do
        up.validate?
      end
      expect(result).to eq(false)
    end

  end

  describe 'up.validate_names' do

    it_behaves_like 'separated values field',
      header: 'X-Up-Validate',
      param: '_up_validate_names',
      reader: -> { up.validate_names }

  end

  describe 'up.validate_name' do

    it 'returns the first validate name' do
      value = controller_eval(headers: { 'X-Up-Validate': 'foo bar' }) do
        up.validate_name
      end

      expect(value).to eq('foo')
    end

    it "returns nil if we're not validating" do
      value = controller_eval do
        up.validate_name
      end

      expect(value).to be_nil
    end

  end

  describe 'up.validate_name?' do

    it 'returns true if the given field name is being validated' do
      value = controller_eval(headers: { 'X-Up-Validate': 'foo bar baz' }) do
        up.validate_name?('bar')
      end

      expect(value).to eq(true)
    end

    it 'returns false if only other field names are being validated' do
      value = controller_eval(headers: { 'X-Up-Validate': 'foo bar baz' }) do
        up.validate_name?('qux')
      end

      expect(value).to eq(false)
    end

    it 'accepts a symbol for the field name' do
      value = controller_eval(headers: { 'X-Up-Validate': 'foo bar baz' }) do
        up.validate_name?(:bar)
      end

      expect(value).to eq(true)
    end

    it "returns false if we're not validating" do
      value = controller_eval do
        up.validate_name?('foo')
      end

      expect(value).to eq(false)
    end

  end

  describe 'up.mode' do

    it_behaves_like 'single-line string field',
      header: 'X-Up-Mode',
      param: '_up_mode',
      reader: -> { up.mode }

  end

  describe 'up.fail_mode' do

    it_behaves_like 'single-line string field',
      header: 'X-Up-Fail-Mode',
      param: '_up_fail_mode',
      reader: -> { up.fail_mode }

  end

  describe 'up.origin_mode' do

    it_behaves_like 'single-line string field',
      header: 'X-Up-Origin-Mode',
      param: '_up_origin_mode',
      reader: -> { up.origin_mode }

  end

  describe 'up.context' do

    it_behaves_like 'hash field',
      header: 'X-Up-Context',
      reader: -> { up.context }

  end

  describe 'up.context[]=' do

    it 'sends a changed context hash as an X-Up-Context response header' do
      controller_eval(headers: { 'X-Up-Context': { 'foo': 'fooValue' }.to_json }) do
        up.context[:bar] = 'barValue'
      end

      expect(response.headers['X-Up-Context']).to match_json(bar: 'barValue')
    end

    it 'escapes high-ASCII characters in the header value, so we can transport it over HTTP' do
      controller_eval(headers: { 'X-Up-Context': { 'foo': 'fooValue' }.to_json }) do
        up.context[:bar] = 'xäy'
      end

      expect(response.headers['X-Up-Context']).to match_json('{"bar": "x\\u00e4y"}')
    end

    it 'changes the value for subsequent calls of up.context[]' do
      value = controller_eval do
        up.context[:bar] = 'barValue'
        up.context[:bar]
      end

      expect(value).to eq('barValue')
    end

    it 'changes the value for subsequent calls of up.fail_context[], since context updates will be applied to whatever layer ends up being updated' do
      value = controller_eval do
        up.context[:bar] = 'barValue'
        up.fail_context[:bar]
      end

      expect(value).to eq('barValue')
    end

    it 'does not send an X-Up-Context response header if the context did not change' do
      controller_eval(headers: { 'X-Up-Context': { foo: 'fooValue' }.to_json }) do
      end

      expect(response.headers['X-Up-Context']).to be_nil
    end

    it 'sends mutated sub-arrays as an X-Up-Context response header' do
      controller_eval(headers: { 'X-Up-Context': { foo: [1, 2, 3] }.to_json }) do
        up.context[:foo] << 4
      end

      expect(response.headers['X-Up-Context']).to match_json(foo: [1, 2, 3, 4])
    end

    it 'sends mutated sub-hashes as an X-Up-Context response header' do
      controller_eval(headers: { 'X-Up-Context': { foo: { bar: 'barValue'} }.to_json }) do
        up.context[:foo][:baz] = 'bazValue'
      end

      expect(response.headers['X-Up-Context']).to match_json(foo: { bar: 'barValue', baz: 'bazValue' })
    end

    it 'escapes a line break in an _up_context_changes param for X-Up-Context' do
      get '/binding_test/text', params: { _up_context_changes: { foo: "bar\r\nbaz" }.to_json }
      expect(response.headers['X-Up-Context']).not_to match(/[\r\n]/)
      expect(response.headers['X-Up-Context']).to match_json(foo: "bar\r\nbaz")
    end

  end

  describe 'up.context.replace' do

    it 'replaces the entire context on the client' do
      controller_eval do
        up.context.replace(foo: 'fooValue')
      end

      expect(response.headers['X-Up-Context']).to match_json(foo: 'fooValue')
    end

    it 'nilifies keys that no longer exist (since the frontend merges)' do
      controller_eval(headers: { 'X-Up-Context': { 'foo': 'fooValue' }.to_json }) do
        up.context.replace(bar: 'barValue')
      end

      expect(response.headers['X-Up-Context']).to match_json(foo: nil, bar: 'barValue')
    end

  end

  describe 'up.context.delete' do

    it 'updates the key with a null value' do
      controller_eval(headers: { 'X-Up-Context': { 'foo': 'fooValue' }.to_json }) do
        up.context.delete(:foo)
      end

      expect(response.headers['X-Up-Context']).to match_json(foo: nil)
    end

  end

  describe 'up.fail_context' do

    subject { controller.up.fail_context }

    it_behaves_like 'hash field',
      header: 'X-Up-Fail-Context',
      reader: -> { up.fail_context }

  end

  describe 'up.fail_context[]=' do

    it 'sends a changed context hash as an X-Up-Context response header' do
      controller_eval(headers: { 'X-Up-Context': { 'foo': 'fooValue' }.to_json }) do
        up.fail_context[:bar] = 'barValue'
      end

      expect(response.headers['X-Up-Context']).to match_json(
        bar: 'barValue'
      )
    end

    it 'changes the value for subsequent calls of up.fail_context[]' do
      value = controller_eval do
        up.fail_context[:bar] = 'barValue'
        up.fail_context[:bar]
      end

      expect(value).to eq('barValue')
    end

    it 'changes the value for subsequent calls of up.context[], since context updates will be applied to whatever layer ends up being updated' do
      value = controller_eval do
        up.fail_context[:bar] = 'barValue'
        up.context[:bar]
      end

      expect(value).to eq('barValue')
    end

    it 'sends mutated sub-arrays as an X-Up-Context response header' do
      controller_eval(headers: { 'X-Up-Fail-Context': { foo: [1, 2, 3] }.to_json }) do
        up.fail_context[:foo] << 4
      end

      expect(response.headers['X-Up-Context']).to match_json(foo: [1, 2, 3, 4])
    end

    it 'sends mutated sub-hashes as an X-Up-Context response header' do
      controller_eval(headers: { 'X-Up-Fail-Context': { foo: { bar: 'barValue'} }.to_json }) do
        up.fail_context[:foo][:baz] = 'bazValue'
      end

      expect(response.headers['X-Up-Context']).to match_json(foo: { bar: 'barValue', baz: 'bazValue' })
    end

  end

  describe 'up.cache.clear' do

    it 'sets an `X-Up-Expire-Cache: *` header' do
      controller_eval do
        Unpoly::Rails::Util.deprecator.silence do
          up.cache.clear
        end
      end

      expect(response.headers['X-Up-Expire-Cache']).to eq('*')
    end

    it 'prints a deprecation warning through the deprecator of unpoly-rails' do
      expect(Unpoly::Rails::Util.deprecator).to receive(:warn).with(/up\.cache\.clear is deprecated/).and_call_original

      controller_eval do
        Unpoly::Rails::Util.deprecator.silence do
          up.cache.clear
        end
      end
    end

    it "registers the deprecator with the app, so the app's deprecation settings apply" do
      expect(Rails.application.deprecators[:unpoly_rails]).to be(Unpoly::Rails::Util.deprecator)
    end

  end

  describe 'up.cache.expire' do

    it_behaves_like 'echoed _up param',
      param: '_up_expire_cache',
      header: 'X-Up-Expire-Cache',
      value: '/foo/*'

    it 'sets an `X-Up-Expire-Cache: *` header' do
      controller_eval do
        up.cache.expire
      end

      expect(response.headers['X-Up-Expire-Cache']).to eq('*')
    end

    it 'sets an X-Up-Expire-Cache header with the given URL pattern' do
      controller_eval do
        up.cache.expire('/foo/*')
      end

      expect(response.headers['X-Up-Expire-Cache']).to eq('/foo/*')
    end

    it 'raises an ArgumentError when writing the response if the given URL pattern contains a line break' do
      expect do
        controller_eval do
          up.cache.expire("/foo\r/bar")
        end
      end.to raise_error(ArgumentError, /X-Up-Expire-Cache must not contain a line break/)
    end

    it 'raises an ArgumentError when redirecting if the given URL pattern contains a line break' do
      expect do
        controller_eval(headers: { 'X-Up-Version' => '3.0.0' }) do
          up.cache.expire("/foo\r/bar")
          redirect_to '/binding_test/text'
        end
      end.to raise_error(ArgumentError, /X-Up-Expire-Cache must not contain a line break/)
    end

    it 'sets no useless `X-Up-Expire-Cache: false` header' do
      controller_eval do
        Unpoly::Rails::Util.deprecator.silence do
          up.cache.expire(false)
        end
      end

      expect(response.headers['X-Up-Expire-Cache']).to eq(nil)
    end

  end

  describe 'up.cache.keep' do

    it 'sets no useless `X-Up-Expire-Cache: false` header' do
      controller_eval do
        Unpoly::Rails::Util.deprecator.silence do
          up.cache.keep
        end
      end

      expect(response.headers['X-Up-Expire-Cache']).to eq(nil)
    end

  end

  describe 'up.cache.evict' do

    it_behaves_like 'echoed _up param',
      param: '_up_evict_cache',
      header: 'X-Up-Evict-Cache',
      value: '/foo/*'

    it 'sets an `X-Up-Evict-Cache: *` header' do
      controller_eval do
        up.cache.evict
      end

      expect(response.headers['X-Up-Evict-Cache']).to eq('*')
    end

    it 'sets an X-Up-Evict-Cache header with the given URL pattern' do
      controller_eval do
        up.cache.evict('/foo/*')
      end

      expect(response.headers['X-Up-Evict-Cache']).to eq('/foo/*')
    end

    it 'raises an ArgumentError when writing the response if the given URL pattern contains a line break' do
      expect do
        controller_eval do
          up.cache.evict("/foo\r/bar")
        end
      end.to raise_error(ArgumentError, /X-Up-Evict-Cache must not contain a line break/)
    end

    it 'sets no useless `X-Up-Evict-Cache: false` header' do
      controller_eval do
        Unpoly::Rails::Util.deprecator.silence do
          up.cache.evict(false)
        end
      end

      expect(response.headers['X-Up-Evict-Cache']).to eq(nil)
    end

  end

  describe 'up.layer.open' do

    it 'sets an `X-Up-Open-Layer: {}` header' do
      controller_eval do
        up.layer.open
      end

      expect(response.headers['X-Up-Open-Layer']).to eq('{}')
    end

    it 'sets the given visual layer options as a JSON-encoded value of X-Up-Open-Layer' do
      options = { size: 'large', mode: 'drawer', target: '#overlay', dismissLabel: 'Close' }

      controller_eval do
        up.layer.open(**options)
      end

      expect(response.headers['X-Up-Open-Layer']).to eq(options.to_json)
    end

    it 'escapes high-ASCII characters in the header value, so we can transport it over HTTP' do
      controller_eval do
        up.layer.open(dismissLabel: 'xäy')
      end

      expect(response.headers['X-Up-Open-Layer']).to eq('{"dismissLabel":"x\\u00e4y"}')
    end

    describe 'option names' do

      it 'converts snake_case names to camelCase' do
        controller_eval do
          up.layer.open(on_accepted_reload: '.company-list')
        end

        expect(response.headers['X-Up-Open-Layer']).to match_json({ onAcceptedReload: '.company-list' })
      end

      it 'writes acronyms in uppercase' do
        controller_eval do
          up.layer.open(dismiss_aria_label: 'Close')
        end

        expect(response.headers['X-Up-Open-Layer']).to match_json({ dismissARIALabel: 'Close' })
      end

      it 'keeps camelCase names unchanged' do
        controller_eval do
          up.layer.open(onAccepted: 'up.reload()', dismissARIALabel: 'Close')
        end

        expect(response.headers['X-Up-Open-Layer']).to match_json({ onAccepted: 'up.reload()', dismissARIALabel: 'Close' })
      end

      it 'does not convert the keys of a context' do
        controller_eval do
          up.layer.open(context: { user_id: 5 })
        end

        expect(response.headers['X-Up-Open-Layer']).to match_json({ context: { user_id: 5 } })
      end

    end

  end

  describe 'up.emit' do

    it 'adds an entry into the X-Up-Events response header' do
      controller_eval do
        up.emit('my:event', { 'foo' => 'bar' })
      end

      expect(response.headers['X-Up-Events']).to match_json([
        { type: 'my:event', foo: 'bar' }
      ])
    end

    it 'adds multiple entries to the X-Up-Events response headers' do
      controller_eval do
        up.emit('my:event', { 'foo' => 'bar' })
        up.emit('other:event', { 'bam' => 'baz' })
      end

      expect(response.headers['X-Up-Events']).to match_json([
        { foo: 'bar', type: 'my:event' },
        { bam: 'baz', type: 'other:event' }
      ])
    end

    it 'escapes high-ASCII characters in the header value, so we can transport it over HTTP' do
      controller_eval(headers: { 'X-Up-Mode': 'modal' }) do
        up.layer.accept('xäy')
      end

      controller_eval do
        up.emit('my:event', { 'foo' => 'xäy' })
      end

      expect(response.headers['X-Up-Events']).to eq('[{"foo":"x\\u00e4y","type":"my:event"}]')
    end

    it 'does not send an X-Up-Events response header if the server emitted no events' do
      controller_eval { }

      expect(response.headers['X-Up-Events']).to be_nil
    end

    it 'escapes a line break in an _up_events param for X-Up-Events' do
      get '/binding_test/text', params: { _up_events: [{ type: "foo\r\nbar" }].to_json }
      expect(response.headers['X-Up-Events']).not_to match(/[\r\n]/)
      expect(response.headers['X-Up-Events']).to match_json([{ type: "foo\r\nbar" }])
    end

    it 'ignores an _up_events param that is valid JSON, but not an array, and logs an error' do
      allow(Rails.logger).to receive(:error).and_call_original
      controller_eval(params: { _up_events: { type: 'foo' }.to_json }) do
        up.emit('my:event')
      end

      expect(response.headers['X-Up-Events']).to match_json([{ type: 'my:event' }])
      expect(Rails.logger).to have_received(:error).with('unpoly-rails: Ignoring unexpected JSON value in X-Up header or _up param')
    end

  end

  describe 'up.layer.emit' do

    it 'adds an entry into the X-Up-Events response header with { layer: "current" } option' do
      controller_eval do
        up.layer.emit('my:event', foo: 'bar')
      end

      expect(response.headers['X-Up-Events']).to match_json([
        { type: 'my:event', foo: 'bar', layer: 'current' }
      ])
    end

  end

  describe 'up.layer.mode' do

    it 'returns the value of the X-Up-Mode header' do
      result = controller_eval(headers: { 'X-Up-Mode': 'foo' }) do
        up.layer.mode
      end
      expect(result).to eq('foo')
    end

  end

  describe 'up.layer.root?' do

    it 'returns true if the X-Up-Mode header is "root"' do
      result = controller_eval(headers: { 'X-Up-Mode': 'root' }) do
        up.layer.root?
      end
      expect(result).to eq(true)
    end

    it 'returns true if the request is a full page load without Unpoly (which always replaces the entire page)' do
      result = controller_eval do
        up.layer.root?
      end
      expect(result).to eq(true)
    end

    it 'returns true if the frontend does not reveal its mode for better cacheability' do
      result = controller_eval(headers: { 'X-Up-Version': '1.0.0' }) do
        up.layer.root?
      end
      expect(result).to eq(true)
    end

    it 'returns false if the X-Up-Mode header is not "root"' do
      result = controller_eval(headers: { 'X-Up-Mode': 'drawer' }) do
        up.layer.root?
      end
      expect(result).to eq(false)
    end

  end

  describe 'up.layer.overlay?' do

    it 'returns true if the X-Up-Mode header is "overlay"' do
      result = controller_eval(headers: { 'X-Up-Mode': 'overlay' }) do
        up.layer.overlay?
      end
      expect(result).to eq(true)
    end

    it 'returns false if the request is a full page load (which always replaces the entire page)' do
      result = controller_eval do
        up.layer.overlay?
      end
      expect(result).to eq(false)
    end

    it 'returns false if the X-Up-Mode header is "root"' do
      result = controller_eval(headers: { 'X-Up-Mode': 'root' }) do
        up.layer.overlay?
      end
      expect(result).to eq(false)
    end

  end

  describe 'up.layer.context' do

    it 'returns the parsed JSON object from the X-Up-Context header' do
      result = controller_eval(headers: { 'X-Up-Context': { 'foo' => 'bar' }.to_json}) do
        up.layer.context.to_h
      end
      expect(result).to eq('foo' => 'bar')
    end

  end

  describe 'up.layer.accept' do

    it 'sets an X-Up-Accept-Layer response header with the given value' do
      controller_eval(headers: { 'X-Up-Mode': 'modal' }) do
        up.layer.accept('foo')
      end

      expect(response.headers['X-Up-Accept-Layer']).to eq('"foo"')
    end

    it 'sets an X-Up-Accept-Layer response header with a null value if no value is given' do
      controller_eval(headers: { 'X-Up-Mode': 'modal' }) do
        up.layer.accept
      end

      expect(response.headers['X-Up-Accept-Layer']).to eq('null')
    end

    it 'raises an error when updating the root layer' do
      accept_root = lambda do
        controller_eval(headers: { 'X-Up-Mode': 'root' }) do
          up.layer.accept('foo')
        end
      end

      expect(&accept_root).to raise_error(/cannot accept/i)
    end

    it 'escapes high-ASCII characters in the header value, so we can transport it over HTTP' do
      controller_eval(headers: { 'X-Up-Mode': 'modal' }) do
        up.layer.accept('xäy')
      end

      expect(response.headers['X-Up-Accept-Layer']).to eq('"x\\u00e4y"')
    end

  end

  describe 'up.layer.dismiss' do

    it 'sets an X-Up-Dismiss-Layer response header with the given value' do
      controller_eval(headers: { 'X-Up-Mode': 'modal' }) do
        up.layer.dismiss('foo')
      end

      expect(response.headers['X-Up-Dismiss-Layer']).to eq('"foo"')
    end

    it 'sets an X-Up-Dismiss-Layer response header with a null value if no value is given' do
      controller_eval(headers: { 'X-Up-Mode': 'modal' }) do
        up.layer.dismiss
      end

      expect(response.headers['X-Up-Dismiss-Layer']).to eq('null')
    end

    it 'raises an error when updating the root layer' do
      dismiss_root = lambda do
        controller_eval(headers: { 'X-Up-Mode': 'root' }) do
          up.layer.dismiss('foo')
        end
      end

      expect(&dismiss_root).to raise_error(/cannot dismiss/i)
    end

    it 'escapes high-ASCII characters in the header value, so we can transport it over HTTP' do
      controller_eval(headers: { 'X-Up-Mode': 'modal' }) do
        up.layer.dismiss('xäy')
      end

      expect(response.headers['X-Up-Dismiss-Layer']).to eq('"x\\u00e4y"')
    end

  end

  describe 'up.fail_layer.mode' do

    it 'returns the value of the X-Up-Fail-Mode header' do
      result = controller_eval(headers: { 'X-Up-Fail-Mode': 'foo' }) do
        up.fail_layer.mode
      end
      expect(result).to eq('foo')
    end

  end

  describe 'up.fail_layer.root?' do

    it 'returns true if the X-Up-Fail-Mode header is "root"' do
      result = controller_eval(headers: { 'X-Up-Fail-Mode': 'root' }) do
        up.fail_layer.root?
      end
      expect(result).to eq(true)
    end

    it 'returns true if the request is a full page load (which always replaces the entire page)' do
      result = controller_eval do
        up.fail_layer.root?
      end
      expect(result).to eq(true)
    end

    it 'returns false if the X-Up-Fail-Mode header is not "root"' do
      result = controller_eval(headers: { 'X-Up-Fail-Mode': 'drawer' }) do
        up.fail_layer.root?
      end
      expect(result).to eq(false)
    end

  end

  describe 'up.fail_layer.overlay?' do

    it 'returns true if the X-Up-Fail-Mode header is "overlay"' do
      result = controller_eval(headers: { 'X-Up-Fail-Mode': 'overlay' }) do
        up.fail_layer.overlay?
      end
      expect(result).to eq(true)
    end

    it 'returns false if the request is a full page load (which always replaces the entire page)' do
      result = controller_eval do
        up.fail_layer.overlay?
      end
      expect(result).to eq(false)
    end

    it 'returns false if the X-Up-Fail-Mode header is "root"' do
      result = controller_eval(headers: { 'X-Up-Fail-Mode': 'root' }) do
        up.fail_layer.overlay?
      end
      expect(result).to eq(false)
    end

  end

  describe 'up.fail_layer.context' do

    it 'returns the parsed JSON object from the X-Up-Fail-Context header' do
      result = controller_eval(headers: { 'X-Up-Fail-Context': { 'foo' => 'bar' }.to_json}) do
        up.fail_layer.context.to_h
      end
      expect(result).to eq('foo' => 'bar')
    end

  end

  describe 'up.origin_layer.mode' do

    it 'returns the value of the X-Up-Origin-Mode header' do
      result = controller_eval(headers: { 'X-Up-Origin-Mode': 'foo' }) do
        up.origin_layer.mode
      end
      expect(result).to eq('foo')
    end

  end

  describe 'up.origin_layer.root?' do

    it 'returns true if the X-Up-Origin-Mode header is "root"' do
      result = controller_eval(headers: { 'X-Up-Origin-Mode': 'root' }) do
        up.origin_layer.root?
      end
      expect(result).to eq(true)
    end

    it 'returns true if the request is a full page load (which always replaces the entire page)' do
      result = controller_eval do
        up.origin_layer.root?
      end
      expect(result).to eq(true)
    end

    it 'returns false if the X-Up-Origin-Mode header is not "root"' do
      result = controller_eval(headers: { 'X-Up-Origin-Mode': 'drawer' }) do
        up.origin_layer.root?
      end
      expect(result).to eq(false)
    end

  end

  describe 'up.origin_layer.overlay?' do

    it 'returns true if the X-Up-Origin-Mode header is "overlay"' do
      result = controller_eval(headers: { 'X-Up-Origin-Mode': 'overlay' }) do
        up.origin_layer.overlay?
      end
      expect(result).to eq(true)
    end

    it 'returns false if the request is a full page load (which always replaces the entire page)' do
      result = controller_eval do
        up.origin_layer.overlay?
      end
      expect(result).to eq(false)
    end

    it 'returns false if the X-Up-Origin-Mode header is "root"' do
      result = controller_eval(headers: { 'X-Up-Origin-Mode': 'root' }) do
        up.origin_layer.overlay?
      end
      expect(result).to eq(false)
    end

  end

  describe 'up.title=' do

    it 'sets an X-Up-Title header to push a document title to the client' do
      controller_eval do
        up.title = 'Title from controller'
      end
      expect(response.headers['X-Up-Title']).to eq('"Title from controller"')
    end

    it 'escapes high-ASCII characters in the header value, so we can transport it over HTTP' do
      controller_eval do
        up.title = 'xäy'
      end
      expect(response.headers['X-Up-Title']).to eq('"x\\u00e4y"')
    end

  end

  describe 'up.reload_from_time' do

    include_examples 'time field',
      header: 'X-Up-Reload-From-Time',
      param: '_up_reload_from_time',
      reader: -> { up.reload_from_time(deprecation: false) }

    it 'falls back to a Time parsed from a If-Modified-Since header' do
      result = controller_eval(headers: { 'If-Modified-Since': 'Wed, 21 Oct 2015 07:28:00 GMT' }) do
        up.reload_from_time(deprecation: false)
      end

      expect(result).to eq(Time.parse('2015-10-21 07:28:00 GMT'))
    end

    it 'returns nil and logs an error if the If-Modified-Since header is not an HTTP date' do
      allow(Rails.logger).to receive(:error).and_call_original
      result = controller_eval(headers: { 'If-Modified-Since': 'garbage' }) do
        up.reload_from_time(deprecation: false)
      end

      expect(result).to be_nil
      expect(Rails.logger).to have_received(:error).with('unpoly-rails: Ignoring malformed If-Modified-Since header')
    end

  end

  describe 'up.reload?' do

    it 'returns true if an X-Up-Reload-From-Time header is given' do
      result = controller_eval(headers: { 'X-Up-Reload-From-Time': '1608714891' }) do
        up.reload?(deprecation: false)
      end

      expect(result).to eq(true)
    end

    it 'returns false if no X-Up-Reload-From-Time header is given' do
      result = controller_eval do
        up.reload?(deprecation: false)
      end

      expect(result).to eq(false)
    end

  end

  describe 'up.safe_callback' do

    it 'prepends the CSP nonce to the given JavaScript string' do
      result = controller_eval do
        up.safe_callback('alert()')
      end

      expect(result).to eq('nonce-secret alert()')
    end

  end

  describe 'redirect_to' do

    it 'preserves Unpoly-related headers for the redirect' do
      get '/binding_test/redirect1', headers: { 'X-Up-Target' => '.foo' }
      expect(response).to be_redirect
      follow_redirect!
      expect(response.body).to eq('.foo')
      expect(response.headers['X-Up-Events']).to match_json([
        { type: 'event1' }
      ])
      expect(response.headers['X-Up-Expire-Cache']).to eq('*')
    end

    it 'preserves Unpoly-releated headers over multiple redirects' do
      get '/binding_test/redirect0', headers: { 'X-Up-Target' => '.foo' }
      expect(response).to be_redirect
      follow_redirect!
      expect(response).to be_redirect
      follow_redirect!
      expect(response.body).to eq('.foo')
      expect(response.headers['X-Up-Events']).to match_json([
        { type: 'event0' },
        { type: 'event1' },
      ])
    end

    it 'does not blow up when a bot passes a hash as a nested param value' do
      get '/binding_test/redirect1?_up_context_changes[foo]=1&_up_events[foo]=1'
      expect(response).to be_redirect
    end

    it 'does not blow up when a bot passes an array as a nested param value' do
      get '/binding_test/redirect1?_up_context_changes[]=1&_up_events[]=1'
      expect(response).to be_redirect
    end

    it 'does not change the history' do
      get '/binding_test/redirect1', headers: { 'X-Up-Target' => '.foo' }
      expect(response).to be_redirect
      follow_redirect!
      expect(response.headers['X-Up-Location']).to end_with('/redirect2')
    end

    it 'preserves a server-set target over redirects' do
      get '/binding_test/change_target_and_redirect', headers: { 'X-Up-Target' => '.target-from-client' }
      expect(response).to be_redirect
      expect(response.headers['X-Up-Target']).to eq('.target-from-server')
      follow_redirect!
      expect(response.headers['X-Up-Target']).to eq('.target-from-server')
    end

    it 'inserts Unpoly-related params before a #hash in the redirect URL' do
      controller_eval(headers: { 'X-Up-Target' => '.foo' }) do
        up.emit('event1')
        redirect_to '/binding_test/redirect2#comments'
      end

      expect(response).to be_redirect
      expect(response.headers['Location']).to match(%r{/binding_test/redirect2\?_up_events=[^#]+#comments\z})
      follow_redirect!
      expect(response.headers['X-Up-Events']).to match_json([
        { type: 'event1' }
      ])
    end

    it 'inserts Unpoly-related params before a #hash when the redirect URL already has a query' do
      controller_eval(headers: { 'X-Up-Target' => '.target-from-client' }) do
        up.target = '.target-from-server'
        redirect_to '/binding_test/redirect2?page=2#comments'
      end

      expect(response).to be_redirect
      expect(response.headers['Location']).to match(%r{/binding_test/redirect2\?page=2&[^#]*_up_target=[^#]+#comments\z})
    end

    it 'does not encode empty fields into the query string' do
      get '/binding_test/empty_redirect', headers: { 'X-Up-Version': '10.0.0', 'X-Up-Target': '#target' }
      expect(response.headers['Location']).to_not include('_up_target')
      expect(response.headers['Location']).to_not include('_up_context_changes')
      expect(response.headers['Location']).to_not include('_up_events')
      expect(response.headers['Location']).to_not include('_up_expire_cache')
      expect(response.headers['Location']).to_not include('_up_evict_cache')
    end

    describe 'when the redirect URL has a #hash' do

      it 'passes the #hash as a param, so it can be echoed in X-Up-Location after the redirect' do
        controller_eval(headers: { 'X-Up-Target' => '.foo' }) do
          redirect_to action: :redirect2, anchor: 'comments'
        end

        expect(response).to be_redirect
        expect(response.headers['Location']).to end_with('/binding_test/redirect2?_up_location_hash=comments#comments')
        follow_redirect!
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/redirect2#comments')
      end

      it 'keeps other params in the echoed location' do
        controller_eval(headers: { 'X-Up-Target' => '.foo' }) do
          redirect_to '/binding_test/redirect2?page=2#comments'
        end

        expect(response.headers['Location']).to end_with('/binding_test/redirect2?page=2&_up_location_hash=comments#comments')
        follow_redirect!
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/redirect2?page=2#comments')
      end

      it 'passes the #hash together with other Unpoly-related params' do
        controller_eval(headers: { 'X-Up-Target' => '.target-from-client' }) do
          up.target = '.target-from-server'
          up.emit('event1')
          redirect_to '/binding_test/redirect2#comments'
        end

        expect(response.headers['Location']).to include('_up_target=')
        expect(response.headers['Location']).to include('_up_events=')
        expect(response.headers['Location']).to include('_up_location_hash=comments')
        follow_redirect!
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/redirect2#comments')
        expect(response.headers['X-Up-Target']).to eq('.target-from-server')
        expect(response.headers['X-Up-Events']).to match_json([
          { type: 'event1' }
        ])
      end

      it 'echoes a #hash with special characters as it appeared in the redirect URL' do
        controller_eval(headers: { 'X-Up-Target' => '.foo' }) do
          redirect_to action: :redirect2, anchor: 'a b/ü'
        end

        follow_redirect!
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/redirect2#a%20b/%C3%BC')
      end

      it 'keeps the #hash over a following redirect to a URL without a #hash, like a browser' do
        controller_eval(headers: { 'X-Up-Target' => '.foo' }) do
          redirect_to '/binding_test/redirect1#comments'
        end

        follow_redirect!
        expect(response).to be_redirect
        expect(response.headers['Location']).to include('_up_location_hash=comments')
        follow_redirect!
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/redirect2#comments')
      end

      it 'does not change the redirect URL for a request without Unpoly' do
        controller_eval do
          redirect_to '/binding_test/redirect2#comments'
        end

        expect(response.headers['Location']).to end_with('/binding_test/redirect2#comments')
      end

    end

  end

  describe 'echoing of the request location' do

    it 'does not echo the current path in an X-Up-Location response header to prevent the user-controlled request URL from exceeding the maximum response header size' do
      get '/binding_test/text'
      expect(response.headers['X-Up-Location']).to be_nil
    end

    describe 'when the request URL contains query params prefixed with "_up-"' do

      it 'removes params prefixed with "_up-"' do
        get '/binding_test/text?_up_1&_up_2=y'
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/text')
      end

      it 'keeps params not prefixed with "_up-"' do
        get '/binding_test/text?_up_1=x&foo=bar&_up_2=y'
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/text?foo=bar')
      end

      it 'does not mangle array params (BUGFIX)' do
        get '/binding_test/text?_up_1=x&foo%5B%5D=bar&foo%5B%5D=qux&_up_location=up_location'
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/text?foo%5B%5D=bar&foo%5B%5D=qux')
      end

      it 'starts the location with a single slash when the request path starts with multiple slashes' do
        get '//binding_test/text?_up_1=x&foo=bar'
        expect(response.headers['X-Up-Location']).to eq('/binding_test/text?foo=bar')
      end

      it 'keeps a path that starts with a single slash' do
        get '/binding_test/text?_up_1=x&foo=bar'
        expect(response.headers['X-Up-Location']).to eq('/binding_test/text?foo=bar')
      end

      it 'does not set X-Up-Location and logs an error if the query contains unescaped non-ASCII characters, which some servers allow' do
        allow(Rails.logger).to receive(:error).and_call_original
        get '/binding_test/text', env: { 'QUERY_STRING' => "_up_1=x&foo=\xC3\xBC".b }
        expect(response).to be_ok
        expect(response.headers['X-Up-Location']).to be_nil
        expect(Rails.logger).to have_received(:error).with('unpoly-rails: Not removing _up params from a malformed request URL')
      end

    end

    describe 'when the request URL contains a _up_location_hash param' do

      it 'appends the #hash to the echoed location' do
        get '/binding_test/text?foo=bar&_up_location_hash=comments'
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/text?foo=bar#comments')
      end

      it 'percent-encodes characters that are not allowed in a #hash, so a line break cannot inject a header' do
        get '/binding_test/text?_up_location_hash=a%23b%C3%BC%0D%0AX-Injected:%20yes'
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/text#a%23b%C3%BC%0D%0AX-Injected:%20yes')
        expect(response.headers['X-Injected']).to be_nil
      end

      it 'ignores a nested param value' do
        get '/binding_test/text?_up_location_hash[]=comments'
        expect(response.headers['X-Up-Location']).to end_with('/binding_test/text')
      end

    end

  end

  describe 'echoing of the request method' do

    it 'echoes the current request method in an X-Up-Method response header' do
      get '/binding_test/text'
      expect(response.headers['X-Up-Method']).to eq('GET')
    end

    it 'echoes the current path after a redirect' do
      put '/binding_test/redirect1'
      expect(response).to be_redirect
      follow_redirect!
      expect(response.headers['X-Up-Method']).to eq('GET')
    end

    it 'echoes a non-GET request method' do
      put '/binding_test/text'
      expect(response.headers['X-Up-Method']).to eq('PUT')
    end

  end

  describe 'request method cookie' do

    describe 'if the request is both non-GET and not a fragment update' do

      it 'echoes the request method in an _up_method cookie ' do
        put '/binding_test/text'
        expect(cookies['_up_method']).to eq('PUT')
      end

    end

    describe 'if the request is not a fragment update, but GET' do

      it 'does not set the cookie' do
        get '/binding_test/text'
        expect(cookies['_up_method']).to be_blank
      end

      it 'deletes an existing cookie' do
        cookies['_up_method'] = 'PUT'
        get '/binding_test/text'
        expect(cookies['_up_method']).to be_blank
      end

    end

    describe 'if the request is non-GET but a fragment update' do

      it 'does not set the cookie' do
        get '/binding_test/text', headers: { 'X-Up-Target' => '.target '}
        expect(cookies['_up_method']).to be_blank
      end

      it 'deletes an existing cookie' do
        cookies['_up_method'] = 'PUT'
        get '/binding_test/text', headers: { 'X-Up-Target' => '.target' }
        expect(cookies['_up_method']).to be_blank
      end

    end

  end

  describe 'tracking of header access for HTTP Vary' do

    it "tracks the request headers accessed and echoes them in the Vary response header" do
      controller_eval do
        up.target
      end

      expect(response.headers['Vary']).to eq('X-Up-Target')
    end

    it 'does not track headers that are already tracked' do
      controller_eval do
        up.target
        up.target
      end

      expect(response.headers['Vary']).to eq('X-Up-Target')
    end

    it "does not track a request header access within an `up.no_vary { }` block" do
      controller_eval do
        up.no_vary do
          up.target
        end

        up.version
      end

      expect(response).to vary_exactly_by('X-Up-Version')
    end

    it "allows to disable tracking request header access up.vary = false" do
      controller_eval do
        up.target
        up.vary = false
        up.version
      end

      expect(response).to vary_exactly_by('X-Up-Target')
    end

    it 'tracks multiple request headers' do
      controller_eval do
        up.target
        up.version
      end

      expect(response).to vary_exactly_by('X-Up-Target', 'X-Up-Version')
    end

    it 'merges an existing Vary header' do
      controller_eval do
        response.headers['Vary'] = 'Foo, Bar'
        up.target
      end

      expect(response).to vary_exactly_by('Foo', 'Bar', 'X-Up-Target')
    end

    it 'does not preserve Vary headers over a a redirect' do
      get '/binding_test/redirect1'

      expect(response).to be_redirect
      expect(response).to vary_exactly_by('X-Up-Mode')

      follow_redirect!

      # Response from action #redirect2
      expect(response).to vary_exactly_by('X-Up-Fail-Mode', 'X-Up-Target')
    end

  end

end
