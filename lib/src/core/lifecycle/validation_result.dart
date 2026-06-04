/// Result of validating a module config's field values (not the dependency graph).
/// Mirrors Unity `ValidationResult`.
class ValidationResult {
  const ValidationResult._(this.isValid, this.errors, this.warnings);

  final bool isValid;
  final List<String> errors;
  final List<String> warnings;

  static const ValidationResult valid =
      ValidationResult._(true, <String>[], <String>[]);

  factory ValidationResult.fail(List<String> errors) =>
      ValidationResult._(false, List.unmodifiable(errors), const []);

  factory ValidationResult.withWarnings(List<String> warnings) =>
      ValidationResult._(true, const [], List.unmodifiable(warnings));
}
