import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ccxgui/bloc/settings_bloc/settings_bloc.dart';
import 'package:ccxgui/models/settings_model.dart';
import 'package:ccxgui/repositories/settings_repository.dart';
import 'package:ccxgui/screens/dashboard/components/add_files.dart';
import 'package:ccxgui/screens/settings/basic_settings.dart';
import 'package:ccxgui/screens/settings/components/custom_dropdown.dart';
import 'package:ccxgui/screens/settings/components/custom_textfield.dart';
import 'package:ccxgui/screens/settings/hardsubx_settings.dart';
import 'package:ccxgui/screens/settings/input_settings.dart';
import 'package:ccxgui/screens/settings/output_settings.dart';
import 'package:ccxgui/utils/constants.dart';

/// Keeps settings in memory: widget tests have no path_provider plugin.
class _MemoryRepository extends SettingsRepository {
  SettingsModel saved = SettingsModel();

  @override
  Future<bool> checkValidJSON() async => true;

  @override
  Future saveSettings(SettingsModel settingsModel) async =>
      saved = settingsModel;

  @override
  Future<SettingsModel> getSettings() async => saved;
}

Future<SettingsBloc> pumpScreen(WidgetTester tester, Widget screen) async {
  tester.view
    ..physicalSize = const Size(1600, 1200)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // The test font draws every glyph as a full square, so the command header
  // overflows its fixed-height app bar; only that layout warning is ignored.
  final onError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (!details.toString().contains('A RenderFlex overflowed')) {
      onError?.call(details);
    }
  };
  addTearDown(() => FlutterError.onError = onError);
  final bloc = SettingsBloc(_MemoryRepository())
    ..add(SettingsUpdatedEvent(SettingsModel()));
  await tester.pumpWidget(
    MaterialApp(home: BlocProvider.value(value: bloc, child: screen)),
  );
  await tester.pumpAndSettle();
  return bloc;
}

/// Scrolls the settings list to the tile titled [title].
Future<Finder> showTile(WidgetTester tester, String title,
    {Type type = ListTile}) async {
  final tile = find.widgetWithText(type, title);
  await tester.scrollUntilVisible(
    tile,
    200,
    scrollable: find
        .descendant(
            of: find.byType(ListView), matching: find.byType(Scrollable))
        .first,
  );
  return tile;
}

Future<void> toggle(WidgetTester tester, String title) async {
  final tile = await showTile(tester, title);
  await tester.tap(find.descendant(of: tile, matching: find.byType(Switch)));
  await tester.pumpAndSettle();
}

Future<void> enterText(WidgetTester tester, String title, String text) async {
  final field = await showTile(tester, title, type: CustomTextField);
  await tester.enterText(
      find.descendant(of: field, matching: find.byType(TextFormField)), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Future<void> choose(WidgetTester tester, String title, String item) async {
  final dropdown = await showTile(tester, title, type: CustomDropDown);
  await tester.tap(find.descendant(
      of: dropdown, matching: find.byType(DropdownButton<String>)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

SettingsModel model(SettingsBloc bloc) =>
    (bloc.state as CurrentSettingsState).settingsModel;

List<String> params(SettingsBloc bloc) =>
    SettingsRepository().getParamsList(model(bloc));

void main() {
  testWidgets('analyze video and WebVTT timestamp map switches emit flags',
      (tester) async {
    final bloc = await pumpScreen(tester, InputSettingsScreen());
    expect(params(bloc), isNot(contains('--analyzevideo')));
    expect(params(bloc), isNot(contains('--timestamp-map')));

    await toggle(tester, 'Analyze video');
    await toggle(tester, 'WebVTT timestamp map');

    expect(params(bloc), containsAll(['--analyzevideo', '--timestamp-map']));
  });

  test('--tpage is repeated once per page, never comma-joined', () {
    final repository = SettingsRepository();
    expect(repository.getParamsList(SettingsModel(tpage: '888')),
        containsAllInOrder(['--tpage', '888']));
    final pages = repository.getParamsList(SettingsModel(tpage: '891, 892,'));
    expect(pages.where((p) => p == '--tpage').length, 2);
    expect(pages, containsAllInOrder(['--tpage', '891', '--tpage', '892']));
    expect(pages, isNot(contains('891, 892,')));
  });

  testWidgets('several teletext pages, or all of them, never both',
      (tester) async {
    final bloc = await pumpScreen(tester, InputSettingsScreen());

    await enterText(tester, 'Teletext page', '891,892');
    expect(model(bloc).tpage, '891,892');
    expect(
        params(bloc), containsAllInOrder(['--tpage', '891', '--tpage', '892']));

    await toggle(tester, 'All teletext pages');
    expect(model(bloc).tpage, '');
    expect(params(bloc), contains('--tpages-all'));
    expect(params(bloc), isNot(contains('--tpage')));

    await enterText(tester, 'Teletext page', '888');
    expect(model(bloc).tpagesAll, false);
    expect(params(bloc), isNot(contains('--tpages-all')));
  });

  testWidgets('SCC frame rate and accurate timing emit their flags',
      (tester) async {
    final bloc = await pumpScreen(tester, OutputSettingsScreen());
    expect(params(bloc), isNot(contains('--scc-framerate')));

    await choose(tester, 'SCC frame rate', '25');
    await toggle(tester, 'SCC accurate timing');

    expect(params(bloc), containsAllInOrder(['--scc-framerate', '25']));
    expect(params(bloc), contains('--scc-accurate-timing'));
  });

  testWidgets('OCR line split and blacklist switches emit their flags',
      (tester) async {
    final bloc = await pumpScreen(tester, HardSubxSettingsScreen());
    expect(params(bloc), isNot(contains('--ocr-line-split')));

    await toggle(tester, 'OCR line split');
    await toggle(tester, 'Disable OCR blacklist');

    expect(
        params(bloc), containsAll(['--ocr-line-split', '--no-ocr-blacklist']));
  });

  testWidgets('report format appears for --out=report and resets without it',
      (tester) async {
    final bloc = await pumpScreen(tester, BasicSettingsScreen());
    expect(find.text('Report format'), findsNothing);

    await choose(tester, 'Output file format', 'report');
    await choose(tester, 'Report format', 'json');
    expect(params(bloc), containsAllInOrder(['--report-format', 'json']));

    await choose(tester, 'Output file format', 'srt');
    expect(find.text('Report format'), findsNothing);
    expect(params(bloc), isNot(contains('--report-format')));
  });

  test('every input format named after an extension can be picked', () {
    // es and ps streams have no extension of their own.
    final named = inputFormats
        .where((format) => !{'auto/default', 'es', 'ps'}.contains(format));
    expect(pickableExtensions, containsAll(named));
  });

  test('saved settings survive an update that adds new ones', () {
    final saved = SettingsModel(append: true, tpage: '888').toJson()
      ..remove('tpagesAll')
      ..remove('reportFormat');
    final upgraded =
        SettingsModel.fromJson(SettingsRepository.withDefaults(saved));
    expect(upgraded.append, true);
    expect(upgraded.tpage, '888');
    expect(upgraded.tpagesAll, false);
    expect(upgraded.reportFormat, 'auto/default');
  });

  test('checkValidJSON keeps the user\'s settings when keys are missing',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('ccxgui');
    addTearDown(() => dir.delete(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => dir.path);
    final saved = SettingsModel(append: true).toJson()..remove('tpagesAll');
    final config = File('${dir.path}/config.json')
      ..writeAsStringSync(jsonEncode(saved));

    expect(await SettingsRepository().checkValidJSON(), true);

    final stored = jsonDecode(config.readAsStringSync());
    expect(stored['append'], true);
    expect(stored['tpagesAll'], false);
  });
}
