class FileExtractorWorker
  @queue = :medium

  def self.perform(stored_file_id)
    return if ReadOnlyMode.enabled?

    f = StoredFile.find(stored_file_id)

    Resque.logger.info(" * [FileExtractor] Extracting metadata from '#{f.file}'")
    f.fetch_metadata_from_file
  end
end