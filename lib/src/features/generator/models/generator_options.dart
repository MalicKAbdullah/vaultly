import 'package:flutter/foundation.dart';

/// What the password generator makes, as the user last set it.
@immutable
final class GeneratorOptions {
  const GeneratorOptions({
    this.length = 20,
    this.uppercase = true,
    this.numbers = true,
    this.symbols = true,
  });

  factory GeneratorOptions.fromJson(Map<String, dynamic> json) =>
      GeneratorOptions(
        length: json['length'] as int,
        uppercase: json['uppercase'] as bool,
        numbers: json['numbers'] as bool,
        symbols: json['symbols'] as bool,
      );

  /// The shortest and longest password the generator offers.
  static const int minLength = 8;
  static const int maxLength = 64;

  final int length;
  final bool uppercase;
  final bool numbers;
  final bool symbols;

  Map<String, dynamic> toJson() => {
        'length': length,
        'uppercase': uppercase,
        'numbers': numbers,
        'symbols': symbols,
      };

  GeneratorOptions copyWith({
    int? length,
    bool? uppercase,
    bool? numbers,
    bool? symbols,
  }) =>
      GeneratorOptions(
        length: length ?? this.length,
        uppercase: uppercase ?? this.uppercase,
        numbers: numbers ?? this.numbers,
        symbols: symbols ?? this.symbols,
      );

  @override
  bool operator ==(Object other) =>
      other is GeneratorOptions &&
      other.length == length &&
      other.uppercase == uppercase &&
      other.numbers == numbers &&
      other.symbols == symbols;

  @override
  int get hashCode => Object.hash(length, uppercase, numbers, symbols);
}
