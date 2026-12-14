classification {
  preset "iam" {
    emit_attributes = ["project"]
    derive "project" {
      from_attribute = "bucket"
      pattern        = "^(?P<value>[0-9]+)-logs$"
      values         = ["fh-dev-svc"]
    }
  }
}
