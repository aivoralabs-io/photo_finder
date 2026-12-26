# frozen_string_literal: true

require 'photo_finder'

# Examples for a source of your own, see docs/custom_sources.md:
#
#   require 'photo_finder/rspec'
#
#   RSpec.describe MySource do
#     it_behaves_like 'a source of photos', see: 'cup of coffee' do
#       let(:source) { described_class.new }
#     end
#   end
#
# see and the rest are a task it has photos for. The hooks (taken, released, refused, banned) are called with its first photo.
RSpec.shared_examples 'a source of photos' do |**task|
  let(:told) { PhotoFinder.check_source(source, hooks: true, **task) }

  it 'gives photos the search can take' do
    expect(told[:faults]).to eq([])
  end

  it 'has at least one that fits the words' do
    see = PhotoFinder::Task.new({ ident: 'check', **task }).see
    fitting = told[:photos].select { |photo| PhotoFinder::Words.score(photo.about, see) >= PhotoFinder::Words::GOOD }
    expect(fitting).not_to be_empty, "none of #{told[:photos].size} has the words of \"#{see}\" in about or tags"
  end
end
