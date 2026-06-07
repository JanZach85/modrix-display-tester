import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'core/display/customer_display_service.dart';
import 'core/update/github_update_service.dart';
import 'core/widgets/modrix_brand_mark.dart';

const appVersion = '1.0.3';

void main() {
  runApp(const DisplayTesterApp());
}

class DisplayTesterApp extends StatelessWidget {
  const DisplayTesterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MODRIX Test displeje',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1976D2)),
        useMaterial3: true,
      ),
      home: const DisplayTesterScreen(),
    );
  }
}

class DisplayTesterScreen extends StatefulWidget {
  const DisplayTesterScreen({super.key});

  @override
  State<DisplayTesterScreen> createState() => _DisplayTesterScreenState();
}

class _DisplayTesterScreenState extends State<DisplayTesterScreen> {
  final _displayService = CustomerDisplayService();
  final _updateService = const GitHubUpdateService(
    owner: 'JanZach85',
    repo: 'modrix-display-tester',
  );
  final _addressController = TextEditingController();
  final _nameController = TextEditingController(text: 'Zákaznický displej');
  final _line1Controller = TextEditingController(text: 'MODRIX POS');
  final _line2Controller = TextEditingController(text: 'TEST DISPLEJE');
  final _line3Controller = TextEditingController(text: 'CELKEM: 123.00 Kc');
  final _line4Controller = TextEditingController(text: 'DEKUJEME');
  final _settingsScrollController = ScrollController();
  final _logs = <String>[];

  List<String> _ports = const <String>[];
  String _type = 'serial';
  String _protocol = 'cd5220';
  String _encoding = 'ascii';
  int _baudRate = 9600;
  int _dataBits = 8;
  String _parity = 'none';
  int _stopBits = 1;
  bool _busy = false;
  String? _lastError;
  bool? _lastOk;
  List<int> _lastBytes = const <int>[];
  Duration? _lastDuration;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshPorts());
  }

  @override
  void dispose() {
    _addressController.dispose();
    _nameController.dispose();
    _line1Controller.dispose();
    _line2Controller.dispose();
    _line3Controller.dispose();
    _line4Controller.dispose();
    _settingsScrollController.dispose();
    super.dispose();
  }

  Future<void> _refreshPorts() async {
    try {
      final ports = await _discoverSerialPorts();
      if (!mounted) return;
      setState(() {
        _ports = ports;
        if (_type == 'serial' &&
            _addressController.text.trim().isEmpty &&
            ports.isNotEmpty) {
          _addressController.text = ports.first;
        }
      });
      _log('Nalezené porty: ${ports.isEmpty ? 'žádné' : ports.join(', ')}');
    } catch (error) {
      if (!mounted) return;
      setState(() => _ports = const <String>[]);
      _log('CHYBA hledání COM portů: $error');
    }
  }

  Future<List<String>> _discoverSerialPorts() async {
    if (!Platform.isWindows) return const <String>[];

    final result = await Process.run(
      'powershell.exe',
      const <String>[
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        r'''
try {
  $ports = [System.IO.Ports.SerialPort]::GetPortNames() | Sort-Object
  @{ ok = $true; ports = @($ports) } | ConvertTo-Json -Compress
} catch {
  @{ ok = $false; error = $_.Exception.Message } | ConvertTo-Json -Compress
}
''',
      ],
    ).timeout(const Duration(seconds: 10));

    final output = result.stdout.toString().trim();
    if (output.isEmpty) {
      throw CustomerDisplayException(
        'Windows serial port discovery returned no data: '
        '${result.stderr.toString().trim()}',
      );
    }
    final payload = jsonDecode(output) as Map<String, dynamic>;
    if (payload['ok'] != true) {
      throw CustomerDisplayException(
        payload['error']?.toString() ?? 'Windows serial port discovery failed',
      );
    }
    final rawPorts = payload['ports'];
    if (rawPorts is List) {
      return rawPorts.map((port) => port.toString()).toList(growable: false);
    }
    if (rawPorts is String && rawPorts.trim().isNotEmpty) {
      return <String>[rawPorts.trim()];
    }
    return const <String>[];
  }

  Map<String, dynamic> _config() {
    return {
      'type': _type,
      'address': _addressController.text.trim(),
      'name': _nameController.text.trim(),
      'protocol': _protocol,
      'encoding': _encoding,
      'baud_rate': _baudRate,
      'data_bits': _dataBits,
      'parity': _parity,
      'stop_bits': _stopBits,
    };
  }

  CustomerDisplayMessage _message() {
    String? optional(TextEditingController controller) {
      final value = controller.text.trim();
      return value.isEmpty ? null : value;
    }

    return CustomerDisplayMessage(
      line1: _line1Controller.text.trim(),
      line2: _line2Controller.text.trim(),
      line3: optional(_line3Controller),
      line4: optional(_line4Controller),
    );
  }

  Future<void> _sendTestMessage() {
    return _runDisplayAction(
      label: 'Test zprávy',
      buildBytes: () => _displayService.generateDisplayBytes(
        _message(),
        _config(),
      ),
    );
  }

  Future<void> _sendPaymentSample() {
    return _runDisplayAction(
      label: 'Test platby',
      buildBytes: () => _displayService.generateDisplayBytes(
        CustomerDisplayMessage.fromPaymentTender(
          total: 123,
          primaryCurrency: 'CZK',
          method: 'hotovost',
          amount: 10,
          currency: 'EUR',
          amountPrimary: 250,
          changeAmount: 127,
        ),
        _config(),
      ),
    );
  }

  Future<void> _sendDiacriticsSample() {
    return _runDisplayAction(
      label: 'Test diakritiky',
      buildBytes: () => _displayService.generateDisplayBytes(
        const CustomerDisplayMessage(
          line1: 'Čeština CP852',
          line2: 'Příliš žluťoučký',
          line3: 'kůň úpěl ďábelsky',
          line4: 'ěščřžýáíéůúňťď',
        ),
        _config(),
      ),
    );
  }

  Future<void> _sendIdle() {
    return _runDisplayAction(
      label: 'Uvítací text',
      buildBytes: () => _displayService.generateDisplayBytes(
        CustomerDisplayMessage.welcome(),
        _config(),
      ),
    );
  }

  Future<void> _clearDisplay() {
    return _runDisplayAction(
      label: 'Vymazání',
      buildBytes: () => _displayService.clearBytes(_config()),
    );
  }

  Future<void> _runDisplayAction({
    required String label,
    required List<int> Function() buildBytes,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _lastError = null;
      _lastOk = null;
    });
    final started = DateTime.now();
    try {
      final bytes = buildBytes();
      final ok = await _displayService.sendBytes(_config(), bytes);
      final duration = DateTime.now().difference(started);
      if (!mounted) return;
      setState(() {
        _lastOk = ok;
        _lastBytes = bytes;
        _lastDuration = duration;
        _lastError = ok ? null : 'Odeslání skončilo bez potvrzení zápisu.';
      });
      _log(
        '${ok ? 'OK' : 'CHYBA'} $label, ${duration.inMilliseconds} ms, '
        'bytes ${CustomerDisplayService.bytesToHex(bytes)}',
      );
    } on CustomerDisplayException catch (error) {
      if (!mounted) return;
      setState(() {
        _lastOk = false;
        _lastError = error.message;
      });
      _log('CHYBA $label: ${error.message}');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _lastOk = false;
        _lastError = error.toString();
      });
      _log('CHYBA $label: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _log(String message) {
    final stamp = DateTime.now().toIso8601String().substring(11, 19);
    setState(() {
      _logs.insert(0, '$stamp  $message');
      if (_logs.length > 200) {
        _logs.removeRange(200, _logs.length);
      }
    });
  }

  Future<void> _checkForUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final info = await _updateService.check(appVersion);
      _log(
        'Aktualizace: aktuální ${info.currentVersion}, '
        'poslední ${info.latestVersion}',
      );
      if (!mounted) return;
      await _showUpdateDialog(info);
    } catch (error) {
      _log('CHYBA aktualizace: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kontrola aktualizace selhala: $error')),
      );
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _showUpdateDialog(GitHubUpdateInfo info) async {
    final title = info.updateAvailable
        ? 'Je dostupná nová verze'
        : 'Aplikace je aktuální';
    final message = info.updateAvailable
        ? 'Aktuální verze: ${info.currentVersion}\n'
            'Dostupná verze: ${info.latestVersion}'
        : 'Používáte verzi ${info.currentVersion}.';
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Zavřít'),
          ),
          if (info.updateAvailable)
            FilledButton.icon(
              onPressed: () async {
                Navigator.of(context).pop();
                final messenger = ScaffoldMessenger.of(this.context);
                final opened = await _updateService.openUpdateUrl(info.url);
                if (!opened) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Nepodařilo se otevřít stránku aktualizace',
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.open_in_new),
              label: const Text('Otevřít'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MODRIX Test displeje'),
        actions: [
          IconButton(
            tooltip: 'Zkontrolovat aktualizace',
            onPressed:
                _checkingUpdate ? null : () => unawaited(_checkForUpdate()),
            icon: _checkingUpdate
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update),
          ),
          IconButton(
            tooltip: 'Obnovit COM porty',
            onPressed: () => unawaited(_refreshPorts()),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Zavřít',
            onPressed: () => exit(0),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 430,
                child: Scrollbar(
                  controller: _settingsScrollController,
                  thumbVisibility: true,
                  trackVisibility: true,
                  interactive: true,
                  thickness: 18,
                  radius: const Radius.circular(12),
                  child: ListView(
                    controller: _settingsScrollController,
                    padding: const EdgeInsets.only(right: 28),
                    children: [
                      const Center(child: ModrixBrandMark(size: 64)),
                      const SizedBox(height: 16),
                      Text(
                        'Samostatný test zákaznického displeje',
                        style: Theme.of(context).textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Verze $appVersion',
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      _buildConnectionCard(),
                      const SizedBox(height: 16),
                      _buildMessageCard(),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  children: [
                    _buildResultPanel(),
                    const SizedBox(height: 16),
                    Expanded(child: _buildLogPanel()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConnectionCard() {
    return _Panel(
      title: 'Připojení',
      child: Column(
        children: [
          DropdownButtonFormField<String>(
            initialValue: _type,
            decoration: const InputDecoration(
              labelText: 'Typ připojení',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'serial', child: Text('Serial / COM')),
              DropdownMenuItem(value: 'network', child: Text('Síť TCP')),
              DropdownMenuItem(value: 'usb', child: Text('USB / soubor')),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _type = value ?? 'serial'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _addressController,
            decoration: InputDecoration(
              labelText: _type == 'network'
                  ? 'Adresa'
                  : _type == 'usb'
                      ? 'Cesta / COM'
                      : 'COM port',
              hintText: _type == 'network'
                  ? '192.168.1.50:9100'
                  : _type == 'usb'
                      ? r'\\.\COM5 nebo /dev/ttyUSB0'
                      : 'COM5',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          if (_ports.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final port in _ports.take(12))
                  ChoiceChip(
                    label: Text(port),
                    selected: _addressController.text.trim() == port,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() => _addressController.text = port),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _protocol,
            decoration: const InputDecoration(
              labelText: 'Protokol',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(
                  value: 'cd5220', child: Text('CD5220 / FV-2030')),
              DropdownMenuItem(value: 'raw_text', child: Text('Pouze text')),
              DropdownMenuItem(
                  value: 'raw_0x01', child: Text('Raw + clear 0x01')),
              DropdownMenuItem(
                  value: 'raw_0x0C', child: Text('Raw + clear 0x0C')),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _protocol = value ?? 'cd5220'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _encoding,
            decoration: const InputDecoration(
              labelText: 'Kódování',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'ascii', child: Text('ASCII fallback')),
              DropdownMenuItem(value: 'cp852', child: Text('CP852')),
              DropdownMenuItem(value: 'cp437', child: Text('CP437')),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _encoding = value ?? 'ascii'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _baudRate,
                  decoration: const InputDecoration(
                    labelText: 'Baud',
                    border: OutlineInputBorder(),
                  ),
                  items: const [9600, 19200, 38400, 115200]
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(value.toString()),
                        ),
                      )
                      .toList(),
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _baudRate = value ?? 9600),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _parity,
                  decoration: const InputDecoration(
                    labelText: 'Parita',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('None')),
                    DropdownMenuItem(value: 'even', child: Text('Even')),
                    DropdownMenuItem(value: 'odd', child: Text('Odd')),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _parity = value ?? 'none'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _dataBits,
                  decoration: const InputDecoration(
                    labelText: 'Data bits',
                    border: OutlineInputBorder(),
                  ),
                  items: const [7, 8]
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(value.toString()),
                        ),
                      )
                      .toList(),
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _dataBits = value ?? 8),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _stopBits,
                  decoration: const InputDecoration(
                    labelText: 'Stop bits',
                    border: OutlineInputBorder(),
                  ),
                  items: const [1, 2]
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(value.toString()),
                        ),
                      )
                      .toList(),
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _stopBits = value ?? 1),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessageCard() {
    return _Panel(
      title: 'Zpráva',
      child: Column(
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Název',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _line1Controller,
            decoration: const InputDecoration(
              labelText: 'Řádek 1',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _line2Controller,
            decoration: const InputDecoration(
              labelText: 'Řádek 2',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _line3Controller,
            decoration: const InputDecoration(
              labelText: 'Řádek 3',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _line4Controller,
            decoration: const InputDecoration(
              labelText: 'Řádek 4',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _sendTestMessage,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.monitor),
                label: const Text('Odeslat test'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _sendPaymentSample,
                icon: const Icon(Icons.payments),
                label: const Text('Platba EUR/CZK'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _sendDiacriticsSample,
                icon: const Icon(Icons.text_fields),
                label: const Text('Diakritika'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _sendIdle,
                icon: const Icon(Icons.waving_hand),
                label: const Text('Uvítací text'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _clearDisplay,
                icon: const Icon(Icons.cleaning_services),
                label: const Text('Vymazat'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResultPanel() {
    final color = _lastOk == null
        ? null
        : _lastOk == true
            ? Colors.green
            : Colors.red;
    return _Panel(
      title: 'Výsledek',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_lastOk == null)
            Text(
              'Zatím bez testu',
              style: Theme.of(context).textTheme.titleMedium,
            )
          else
            Text(
              _lastOk == true ? 'OK' : 'Chyba',
              style: Theme.of(context)
                  .textTheme
                  .headlineMedium
                  ?.copyWith(color: color, fontWeight: FontWeight.w700),
            ),
          if (_lastError != null) ...[
            const SizedBox(height: 8),
            Text(_lastError!, style: TextStyle(color: color)),
          ],
          if (_lastDuration != null) ...[
            const SizedBox(height: 12),
            _InfoLine('Odezva', '${_lastDuration!.inMilliseconds} ms'),
          ],
          if (_lastBytes.isNotEmpty) ...[
            const SizedBox(height: 12),
            _InfoLine('Bajty', '${_lastBytes.length}'),
            const SizedBox(height: 8),
            SelectableText(
              CustomerDisplayService.bytesToHex(_lastBytes),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLogPanel() {
    return _Panel(
      title: 'Log',
      child: _logs.isEmpty
          ? const Text('Zatím bez záznamu.')
          : ListView.builder(
              itemCount: _logs.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(_logs[index]),
              ),
            ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}
