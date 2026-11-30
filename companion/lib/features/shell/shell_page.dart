import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:couchkit_remote/core/ui/describe_error.dart';
import 'package:couchkit_remote/data/models/app_kind.dart';
import 'package:couchkit_remote/data/models/tv_endpoint.dart';
import 'package:couchkit_remote/data/tv_repository.dart';
import 'package:provider/provider.dart';

import 'package:couchkit_remote/core/di/injector.dart';
import 'package:couchkit_remote/core/navigation/router.dart';
import 'package:couchkit_remote/data/tv_service_factory.dart';
import 'package:couchkit_remote/features/home/home_controller.dart';
import 'package:couchkit_remote/features/home/home_tab.dart';
import 'package:couchkit_remote/features/launcher/launcher_tab.dart';
import 'package:couchkit_remote/features/panels/panels_tab.dart';

/// Casca do app: Inicio, Apps da TV e Paineis.
class ShellPage extends StatefulWidget {
  const ShellPage({super.key});

  static const route = '/';

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  int _index = 0;
  static const _shares = MethodChannel('couchkit/share');

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      _shares.setMethodCallHandler((_) => _takeShare());
      WidgetsBinding.instance.addPostFrameCallback((_) => _takeShare());
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) {
      _shares.setMethodCallHandler(null);
    }
    super.dispose();
  }

  Future<void> _takeShare() async {
    if (!mounted) {
      return;
    }
    File? image;
    try {
      final item = await _shares.invokeMapMethod<String, String>('take');
      if (item == null || !mounted) {
        return;
      }
      final path = item['path'];
      final links = RegExp(
        r'https?://[^\s]+',
        caseSensitive: false,
      ).allMatches(item['text'] ?? '');
      final url = links.length == 1
          ? Uri.tryParse(links.single.group(0)!)
          : null;
      if (path != null) {
        image = File(path);
      } else if (url == null ||
          !['http', 'https'].contains(url.scheme) ||
          url.host.isEmpty) {
        showMessage(context, 'Compartilhe um link HTTP ou HTTPS.');
        return;
      }
      final injector = context.read<Injector>();
      final repository = injector.get<TvRepository>();
      final endpoints = await repository.load();
      final names = await repository.loadNames();
      if (!mounted) {
        return;
      }
      final choices = endpoints.where(
        (e) =>
            e.kind == AppKind.phonecast ||
            (image == null && e.kind == AppKind.phonebro),
      );
      if (choices.isEmpty) {
        showMessage(
          context,
          'Pareie o PhoneCast com uma TV antes de compartilhar.',
        );
        return;
      }
      final target = await showDialog<TvEndpoint>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Enviar para a TV'),
          children: [
            for (final e in choices)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, e),
                child: Text('${names[e.host] ?? e.host} · ${e.kind.label}'),
              ),
          ],
        ),
      );
      if (target == null || !mounted) {
        return;
      }
      final services = injector.get<TvServiceFactory>();
      var message = 'Link enviado.';
      if (image != null) {
        message = await services
            .cast(target)
            .sendFile(image, mimeType: item['type']);
      } else if (target.kind == AppKind.phonecast) {
        message = await services.cast(target).sendLink(url.toString());
      } else {
        await services.phonebro(target).navigate(url.toString());
      }
      if (mounted) {
        showMessage(context, message);
      }
    } on Exception catch (e) {
      if (mounted) {
        showMessage(context, describeError(e));
      }
    } finally {
      if (image != null && await image.exists()) {
        await image.delete();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final injector = context.read<Injector>();
    final endpoint = context.watch<HomeController>().hub;
    final hub = endpoint == null
        ? null
        : injector.get<TvServiceFactory>().hub(endpoint);
    final router = injector.get<RouterService>();
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeTab(hub: hub, endpoint: endpoint),
          LauncherTab(
            hub: hub,
            endpoint: endpoint,
            onPair: () => router.push<void>(context, '/add'),
          ),
          PanelsTab(hub: hub),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Início',
          ),
          NavigationDestination(
            icon: Icon(Icons.apps_outlined),
            selectedIcon: Icon(Icons.apps),
            label: 'Apps da TV',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Painéis',
          ),
        ],
      ),
    );
  }
}
