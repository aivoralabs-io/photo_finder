# frozen_string_literal: true

RSpec.describe PhotoFinder::Http do
  def follow(url) = described_class.follow(url, max_bytes: 100, within: 5)

  it 'goes only over https to public addresses' do
    { 'http://a.test/1' => /not https/, 'https://a.test:8443/1' => /port/, 'https://me:pass@a.test/1' => /password/, 'file:///etc/passwd' => /not https/, 'https://' => /address|https/ }
      .each { |url, message| expect { follow(url) }.to raise_error(described_class::Refused, message) }

    %w[127.0.0.1 10.1.2.3 192.168.1.1 172.20.0.1 169.254.169.254 100.64.1.1 0.0.0.0 ::1 fe80::1 fd00::1 ::ffff:10.0.0.1 64:ff9b::a00:1].each do |address|
      PhotoFinder.config.resolver = ->(_) { ['93.184.215.14', address] }
      expect { follow('https://a.test/1') }.to raise_error(described_class::Refused, /private/), address
    end
    PhotoFinder.config.resolver = nil
    expect { follow('https://127.0.0.1/1') }.to raise_error(described_class::Refused, /private/)
    expect(WebMock).not_to have_requested(:any, /./)
  end

  it 'checks where a redirect leads' do
    stub_request(:get, 'https://a.test/1').to_return(status: 302, headers: { 'Location' => 'https://b.test/2' })
    stub_request(:get, 'https://b.test/2').to_return(body: 'file')
    expect(follow('https://a.test/1').body).to eq('file')

    PhotoFinder.config.resolver = ->(host) { [host == 'b.test' ? '10.0.0.1' : '93.184.215.14'] }
    expect { follow('https://a.test/1') }.to raise_error(described_class::Refused, /private/)
    stub_request(:get, 'https://a.test/1').to_return(status: 302, headers: { 'Location' => 'http://a.test/2' })
    expect { follow('https://a.test/1') }.to raise_error(described_class::Refused, /not https/)
    stub_request(:get, 'https://a.test/1').to_return(status: 302, headers: { 'Location' => '/1' })
    expect { follow('https://a.test/1') }.to raise_error(PhotoFinder::Error, /too many redirects/)
  end

  it 'tells a key to no other host than its own' do
    stub_request(:get, 'https://a.test/1').to_return(status: 307, headers: { 'Location' => '/2' })
    stub_request(:get, 'https://a.test/2').to_return(status: 307, headers: { 'Location' => 'https://b.test/3' })
    described_class.follow('https://a.test/1', headers: { 'X-Api-Key' => 'secret' })

    expect(WebMock).to have_requested(:get, 'https://a.test/2').with(headers: { 'X-Api-Key' => 'secret' })
    expect(WebMock).to(have_requested(:get, 'https://b.test/3').with { !_1.headers.key?('X-Api-Key') })
  end

  it 'reads no more than it may' do
    stub_request(:get, 'https://a.test/1').to_return(body: 'x' * 101)
    expect(follow('https://a.test/1')).to have_attributes(truncated: true, body: 'x' * 100)
  end

  it 'tells how to reach whoever runs it to Wikimedia alone' do
    keys(WIKIMEDIA_CONTACT: 'https://a.test/contact')
    expect(described_class.user_agent('commons.wikimedia.org')).to include('https://a.test/contact')
    expect(described_class.user_agent('pixabay.com')).not_to include('a.test')
    expect(described_class.user_agent('evilwikimedia.org')).not_to include('a.test')
  end
end
