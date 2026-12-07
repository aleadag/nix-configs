{
  quota_buckets = [
    {
      bucket = "codex";
      auth_source = "codex";
    }
    { bucket = "antigravity"; }
  ];
  evaluator = {
    provider = "ollama";
    model = "d3:4b-16k";
  };
  thresholds = {
    risky = 0.6;
    choiceConfidence = 0.45;
  };
}
