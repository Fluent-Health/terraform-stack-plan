classification {
  preset "iam" {
    emit_attributes = ["project"]
    derive "project" {
      resource_type_pattern = "^google_storage_bucket_iam_"
      from_attribute        = "bucket"
      pattern               = "^(?P<value>[0-9]+)-asia-south1-cloudbuild-logs$"
      values = {
        "417981245547" = "fh-dev-svc"
        "675376713636" = "fh-test-svc"
      }
    }
    derive "project" {
      from_attribute = "bucket"
      pattern        = "^(?P<value>.+)-build-cache$"
    }
  }
}
