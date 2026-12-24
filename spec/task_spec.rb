# frozen_string_literal: true

RSpec.describe PhotoFinder::Task do
  def task(**told) = described_class.new({ see: 'cup of coffee', **told })

  it 'needs only what must be seen' do
    expect(task).to have_attributes(ident: 'cup-of-coffee', shape: 'wide', min_width: 1200, min_height: 600, kind: 'photo', credit?: false, phrases: ['cup of coffee'])
    expect(task(shape: 'tall', min_width: 1400)).to have_attributes(min_width: 1400, min_height: 1800)
    expect(task(neighbours: 'espresso cup').phrases).to eq(['cup of coffee', 'espresso cup'])
  end

  it 'takes the name of its file for the ident' do
    path = File.join(folder, 'cup.yml')
    File.write(path, "see: cup of coffee\nnot: [jug]\n")

    expect(described_class.read(path)).to have_attributes(ident: 'cup', unwanted: ['jug'])
  end

  it 'says what is wrong with it' do
    { { see: ' ' } => /what must be seen/, { size: 5 } => /unknown in the task: size/, { shape: 'round' } => /no shape round/, { kind: 'film' } => /no kind film/,
      { min_width: '1200' } => /not a size/, { ident: '../cup' } => /not a name of a file/, { ident: 'cups/../../cup' } => /not a name/ }.each do |told, message|
      expect { task(**told) }.to raise_error(PhotoFinder::TaskError, message)
    end
    expect { described_class.read(File.join(folder, 'none.yml')) }.to raise_error(PhotoFinder::TaskError, /ENOENT/)
  end
end
