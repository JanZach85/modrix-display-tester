import 'dart:async';
import 'dart:convert';
import 'dart:io';

class CustomerDisplayException implements Exception {
  const CustomerDisplayException(this.message);

  final String message;

  @override
  String toString() => message;
}

class CustomerDisplayMessage {
  const CustomerDisplayMessage({
    required this.line1,
    required this.line2,
    this.line3,
    this.line4,
  });

  final String line1;
  final String line2;
  final String? line3;
  final String? line4;

  factory CustomerDisplayMessage.welcome() {
    return const CustomerDisplayMessage(
      line1: 'Dobry den',
      line2: 'MODRIX POS',
    );
  }

  factory CustomerDisplayMessage.fromPaymentTender({
    required double total,
    required String primaryCurrency,
    required String method,
    required double amount,
    required String currency,
    required double amountPrimary,
    double? changeAmount,
  }) {
    final primary = _displayCurrency(primaryCurrency);
    final tenderCurrency = _displayCurrency(currency);
    if (currency.trim().toUpperCase() != primaryCurrency.trim().toUpperCase() ||
        (changeAmount ?? 0) > 0) {
      return CustomerDisplayMessage(
        line1: 'CELKEM: ${total.toStringAsFixed(2)} $primary',
        line2: 'PRIJATO: ${amount.toStringAsFixed(2)} $tenderCurrency',
        line3: 'ZAPOC: ${amountPrimary.toStringAsFixed(2)} $primary',
        line4: 'VRATIT: ${(changeAmount ?? 0).toStringAsFixed(2)} $primary',
      );
    }
    return CustomerDisplayMessage(
      line1: 'CELKEM: ${total.toStringAsFixed(2)} $primary',
      line2: method.toUpperCase(),
    );
  }
}

String _displayCurrency(String currency) {
  return currency.trim().toUpperCase() == 'CZK' ? 'Kc' : currency.trim();
}

class CustomerDisplayService {
  static const int displayWidth = 20;

  List<int> clearBytes(Map<String, dynamic> config) {
    if (_useRawTextProtocol(config)) return const <int>[];
    if (_useCd5220Protocol(config)) return const <int>[0x1B, 0x40];
    return <int>[_getClearByte(config)];
  }

  List<int> generateDisplayBytes(
    CustomerDisplayMessage message,
    Map<String, dynamic> config,
  ) {
    final encoding = _encoding(config);
    if (_useRawTextProtocol(config)) {
      return _generateRawTextBytes(message, encoding);
    }
    if (_useCd5220Protocol(config)) {
      return _generateCd5220Bytes(message, encoding);
    }
    final bytes = <int>[_getClearByte(config)];
    void addLine(String line) {
      bytes.addAll(_toDisplayBytes(line, displayWidth, encoding));
      bytes.addAll(const <int>[0x0D, 0x0A]);
    }

    addLine(message.line1);
    addLine(message.line2);
    if (message.line3 != null) addLine(message.line3!);
    if (message.line4 != null) addLine(message.line4!);
    return bytes;
  }

  Future<bool> sendBytes(Map<String, dynamic> config, List<int> bytes) async {
    final type = config['type']?.toString().trim().toLowerCase() ?? 'serial';
    final address = config['address']?.toString().trim() ?? '';
    if (address.isEmpty) {
      throw const CustomerDisplayException('Adresa displeje není vyplněná.');
    }

    switch (type) {
      case 'serial':
      case 'rs232':
        return _sendViaSerial(address, bytes, config);
      case 'usb':
        return _sendViaUsb(address, bytes, config);
      case 'network':
      case 'tcp':
      case 'tcp/ip':
        return _sendViaTcp(address, bytes);
      default:
        throw CustomerDisplayException('Nepodporovaný typ displeje: $type');
    }
  }

  static String bytesToHex(List<int> bytes) {
    return bytes
        .map((byte) => byte.toRadixString(16).toUpperCase().padLeft(2, '0'))
        .join(' ');
  }

  Future<bool> _sendViaTcp(String address, List<int> bytes) async {
    final parts = address.split(':');
    final host = parts.first.trim();
    final port =
        parts.length > 1 ? int.tryParse(parts[1].trim()) ?? 9100 : 9100;
    Socket? socket;
    try {
      socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 5),
      );
      socket.add(bytes);
      await socket.flush();
      await socket.close();
      return true;
    } catch (e) {
      socket?.destroy();
      throw CustomerDisplayException('TCP zápis selhal: $e');
    }
  }

  Future<bool> _sendViaUsb(
    String address,
    List<int> bytes,
    Map<String, dynamic> config,
  ) async {
    if (Platform.isWindows &&
        RegExp(r'^COM\d+$', caseSensitive: false).hasMatch(address.trim())) {
      return _sendViaSerial(address, bytes, config);
    }
    try {
      final file = File(address);
      if (!await file.exists()) {
        throw CustomerDisplayException('Cesta neexistuje: $address');
      }
      final raf = await file.open(mode: FileMode.writeOnly);
      try {
        await raf.writeFrom(bytes);
        await raf.flush();
        return true;
      } finally {
        await raf.close();
      }
    } catch (e) {
      if (e is CustomerDisplayException) rethrow;
      throw CustomerDisplayException('USB zápis selhal: $e');
    }
  }

  Future<bool> _sendViaSerial(
    String portName,
    List<int> bytes,
    Map<String, dynamic> config,
  ) async {
    final name = portName.trim();
    if (name.isEmpty) {
      throw const CustomerDisplayException('COM port není vyplněný.');
    }

    if (Platform.isWindows) {
      return _sendViaWindowsSerial(name, bytes, config);
    }

    throw const CustomerDisplayException(
      'Serial zápis je v testeru podporovaný jen na Windows.',
    );
  }

  Future<bool> _sendViaWindowsSerial(
    String portName,
    List<int> bytes,
    Map<String, dynamic> config,
  ) async {
    final payload = base64Encode(bytes);
    final baudRate = (_intConfig(config['baud_rate']) ?? 9600).toString();
    final dataBits = (_intConfig(config['data_bits']) ?? 8).toString();
    final parity = _serialParityName(config['parity']?.toString());
    final stopBits = _serialStopBitsName(config['stop_bits']);

    const script = r'''
$ErrorActionPreference = "Stop"
try {
  $portName = $args[0]
  $baudRate = [int]$args[1]
  $dataBits = [int]$args[2]
  $parityName = $args[3]
  $stopBitsName = $args[4]
  $payload = $args[5]

  if ([string]::IsNullOrWhiteSpace($portName)) {
    throw "COM port is empty."
  }

  $parity = [System.Enum]::Parse([System.IO.Ports.Parity], $parityName, $true)
  $stopBits = [System.Enum]::Parse([System.IO.Ports.StopBits], $stopBitsName, $true)
  $bytes = [Convert]::FromBase64String($payload)

  $port = [System.IO.Ports.SerialPort]::new($portName, $baudRate, $parity, $dataBits, $stopBits)
  $port.WriteTimeout = 1500
  $port.ReadTimeout = 300
  $port.Handshake = [System.IO.Ports.Handshake]::None
  $port.DtrEnable = $true
  $port.RtsEnable = $true

  try {
    $port.Open()
    $port.Write($bytes, 0, $bytes.Length)
    $port.BaseStream.Flush()
    @{ ok = $true; port = $portName; bytes = $bytes.Length } | ConvertTo-Json -Compress
  } finally {
    if ($port -ne $null) {
      if ($port.IsOpen) { $port.Close() }
      $port.Dispose()
    }
  }
} catch {
  @{ ok = $false; error = $_.Exception.Message; type = $_.Exception.GetType().FullName } | ConvertTo-Json -Compress
}
''';

    try {
      final result = await Process.run(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-Command',
          script,
          portName,
          baudRate,
          dataBits,
          parity,
          stopBits,
          payload,
        ],
      ).timeout(const Duration(seconds: 8));

      final output = result.stdout.toString().trim();
      if (output.isEmpty) {
        final error = result.stderr.toString().trim();
        throw CustomerDisplayException(
          'Serial helper nevrátil výsledek${error.isEmpty ? '' : ': $error'}',
        );
      }
      final decoded = jsonDecode(output) as Map<String, dynamic>;
      if (decoded['ok'] == true) {
        return true;
      }
      throw CustomerDisplayException(
        'Serial zápis selhal: '
        '${decoded['error']?.toString() ?? 'neznámá chyba'}',
      );
    } on TimeoutException {
      throw const CustomerDisplayException(
        'Serial zápis selhal: timeout helperu.',
      );
    } catch (e) {
      if (e is CustomerDisplayException) rethrow;
      throw CustomerDisplayException('Serial zápis selhal: $e');
    }
  }

  static String _serialParityName(String? parity) {
    switch (parity?.trim().toLowerCase()) {
      case 'odd':
      case 'o':
        return 'Odd';
      case 'even':
      case 'e':
        return 'Even';
      default:
        return 'None';
    }
  }

  static String _serialStopBitsName(Object? value) {
    final stopBits = _intConfig(value) ?? 1;
    switch (stopBits) {
      case 2:
        return 'Two';
      default:
        return 'One';
    }
  }

  static int? _intConfig(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  static String _protocol(Map<String, dynamic> config) {
    final protocol = config['protocol']?.toString().trim().toLowerCase();
    if (protocol == 'raw_text') return 'raw_text';
    if (protocol == 'raw' || protocol == 'raw_0x01' || protocol == 'raw_0x0c') {
      return 'raw';
    }
    return 'cd5220';
  }

  static bool _useCd5220Protocol(Map<String, dynamic> config) {
    return _protocol(config) == 'cd5220';
  }

  static bool _useRawTextProtocol(Map<String, dynamic> config) {
    return _protocol(config) == 'raw_text';
  }

  static int _getClearByte(Map<String, dynamic> config) {
    final protocol = config['protocol']?.toString().trim().toLowerCase();
    if (protocol == 'raw_0x0c') return 0x0C;
    return 0x01;
  }

  static String _encoding(Map<String, dynamic> config) {
    final encoding = config['encoding']?.toString().trim().toLowerCase();
    if (encoding == 'cp852' || encoding == 'cp437') return encoding!;
    return 'ascii';
  }

  static const Map<int, int> _cp852 = {
    0x00C1: 0xB5,
    0x00E1: 0xA0,
    0x010C: 0xAC,
    0x010D: 0x9F,
    0x010E: 0xD2,
    0x010F: 0xD4,
    0x00C9: 0x90,
    0x00E9: 0x82,
    0x011A: 0xB7,
    0x011B: 0xD8,
    0x00CD: 0xD6,
    0x00ED: 0xA1,
    0x0147: 0xD5,
    0x0148: 0xE5,
    0x00D3: 0xE0,
    0x00F3: 0xA2,
    0x0158: 0xFC,
    0x0159: 0xFD,
    0x0160: 0xE6,
    0x0161: 0xE7,
    0x0164: 0x9B,
    0x0165: 0x9C,
    0x00DA: 0xE9,
    0x00FA: 0xA3,
    0x016E: 0xDE,
    0x016F: 0x85,
    0x00DD: 0xED,
    0x00FD: 0xEC,
    0x017D: 0xA6,
    0x017E: 0xA7,
  };

  static const Map<int, int> _cp437 = {
    0x00C9: 0x90,
    0x00E9: 0x82,
    0x00E1: 0xA0,
    0x00ED: 0xA1,
    0x00F3: 0xA2,
    0x00FA: 0xA3,
    0x00F1: 0xA4,
    0x00D1: 0xA5,
    0x00FC: 0x81,
    0x00DC: 0x9A,
    0x00F6: 0x94,
    0x00D6: 0x99,
    0x00E4: 0x84,
    0x00C4: 0x8E,
    0x00E7: 0x87,
    0x00C7: 0x80,
    0x010C: 0x43,
    0x010D: 0x63,
    0x010E: 0x44,
    0x010F: 0x64,
    0x011A: 0x45,
    0x011B: 0x65,
    0x0147: 0x4E,
    0x0148: 0x6E,
    0x0158: 0x52,
    0x0159: 0x72,
    0x0160: 0x53,
    0x0161: 0x73,
    0x0164: 0x54,
    0x0165: 0x74,
    0x016E: 0x55,
    0x016F: 0x75,
    0x017D: 0x5A,
    0x017E: 0x7A,
  };

  static List<int> _generateCd5220Bytes(
    CustomerDisplayMessage message,
    String encoding,
  ) {
    final bytes = <int>[];
    void addLine(String line, bool upper) {
      bytes.addAll(<int>[0x1B, 0x51, upper ? 0x41 : 0x42]);
      bytes.addAll(_toFixedDisplayBytes(line, displayWidth, encoding));
      bytes.add(0x0D);
    }

    addLine(message.line1, true);
    addLine(message.line2, false);
    if (message.line3 != null) addLine(message.line3!, true);
    if (message.line4 != null) addLine(message.line4!, false);
    return bytes;
  }

  static List<int> _generateRawTextBytes(
    CustomerDisplayMessage message,
    String encoding,
  ) {
    final lines = <String>[
      message.line1,
      message.line2,
      if (message.line3 != null) message.line3!,
      if (message.line4 != null) message.line4!,
    ];
    final bytes = <int>[];
    for (var i = 0; i < lines.length; i++) {
      bytes.addAll(_toDisplayBytes(lines[i], displayWidth, encoding));
      bytes.add(0x0D);
      if (i < lines.length - 1) bytes.add(0x0A);
    }
    return bytes;
  }

  static List<int> _toFixedDisplayBytes(
    String value,
    int width,
    String encoding,
  ) {
    final bytes = _toDisplayBytes(value, width, encoding);
    if (bytes.length < width) {
      bytes.addAll(List<int>.filled(width - bytes.length, 0x20));
    }
    return bytes;
  }

  static List<int> _toDisplayBytes(String value, int maxLen, String encoding) {
    final trimmed = value.length > maxLen ? value.substring(0, maxLen) : value;
    final bytes = <int>[];
    for (final rune in trimmed.runes) {
      if (encoding == 'cp852' && _cp852.containsKey(rune)) {
        bytes.add(_cp852[rune]!);
      } else if (encoding == 'cp437') {
        bytes.add(_cp437[rune] ??
            (rune >= 0x20 && rune <= 0x7E ? (rune & 0xFF) : 0x20));
      } else {
        bytes.add(rune >= 0x20 && rune <= 0x7E ? (rune & 0xFF) : 0x20);
      }
    }
    return bytes;
  }
}
