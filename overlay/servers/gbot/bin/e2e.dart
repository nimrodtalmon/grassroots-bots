/// End to end over the real layer, on one machine: a rendezvous server (rv_agent.glp over a headless layer marked
/// as a server), the Grassroots Bot, and Alice, a person's agent driven as the phone's screen drives it.  Alice
/// accepts the bot (vouch), opens the bot's invitation link, and the two become friends through the server; she
/// gets Chess, invites the bot, establishes, says yes to what it asks, and moves e2-e4; the bot answers.  A headless
/// agent has no attestation, so the bot accepts Alice too, as a phone's attestation would admit her.
///
///   dart run bin/e2e.dart --programs <programs> [--minutes 6]
///
/// With --offered, Alice gets Chess from the bot, which gives it to each friend (GPD:3), instead of from her own file.
///
/// Prints each step and exits 0 when the bot has answered Alice's move, 1 otherwise.
library;

import 'dart:async';
import 'dart:io';

import 'package:glp_packages/glp_packages.dart';
import 'package:glp_runtime/multiagent/agent_runtime.dart';
import 'package:glp_runtime/multiagent/agent_state_store.dart';
import 'package:glp_runtime/multiagent/glp_network.dart' as glp show PubKey, Application;
import 'package:glp_runtime/packages/package_channel.dart';
import 'package:glp_runtime/wire/artefact.dart' show Artefact;
import 'package:grassroots_networking_core/grassroots_networking_core.dart' hide Application;
import 'package:grassroots_networking_core/src/headless/identity_file.dart';

import '../../../networking/glue/lib/headless_glp_network.dart';
import '../../../glp_multiagent/lib/grassroots_bot.dart';
import '../../../glp_multiagent/lib/manifests/superapp_ui.dart';
import '../../../glp_multiagent/lib/superapp_host.dart';
import '../../../glp_multiagent/lib/ui_runtime/bridge.dart' show questionAt, OpenConstruct;
import '../../../glp_multiagent/lib/ui_runtime/runtime.dart';
import '../../../glp_multiagent/lib/ui_runtime/term.dart';

const String chessPkg = 'chess@fa576538de0de0c1b2634077ffd947801318cbca09ab82a85ab51681fc66e0db';
const String tttPkg = 'tictactoe@1001e1702e06b9b20226aaa3d7a2cde23fd0f3e324530fdfdbefe3832f02dbbd';
final Stopwatch clock = Stopwatch()..start();
void say(String l) => stdout.writeln('[${(clock.elapsedMilliseconds / 1000).toStringAsFixed(1)}s] $l');

Future<void> until(bool Function() test, String what, Duration within) async {
  final end = DateTime.now().add(within);
  while (!test()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('waited for $what');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// The question of a stream the person writes: input(P) in its view, or at the tail after the elements drawn.
GList? streamQuestion(GTerm view) {
  var v = view;
  while (v is GStruct && v.functor == '.' && v.args.length == 2) {
    v = v.args[1];
  }
  return questionAt(v);
}

GList? questionIn(GTerm v) {
  final p = questionAt(v);
  if (p != null) return p;
  final kids = v is GStruct ? v.args : (v is GList ? v.items : const <GTerm>[]);
  for (final a in kids) {
    final q = questionIn(a);
    if (q != null) return q;
  }
  return null;
}

bool request(UiRuntime home, GTerm r) {
  for (final c in home.bridge.constructs) {
    if (ctorArgs(c.widget).$1 != 'input_box') continue;
    final p = streamQuestion(c.view);
    if (p == null) continue;
    home.bridge.grant(c.id, p, r);
    return true;
  }
  return false;
}

List<GTerm> notices(UiRuntime home) {
  final v = home.bridge.construct(0)?.view;
  return [
    if (v is GList)
      for (final m in v.items)
        if (ctorArgs(m).$2.length >= 3) ctorArgs(m).$2[2]
  ];
}

List<GTerm> atoms(UiRuntime r) {
  final v = r.bridge.construct(0)?.view;
  var out = const <GTerm>[];
  if (v is GList) {
    for (final e in v.items) {
      final (f, xs) = ctorArgs(e);
      if (f == 'view' && xs.length == 5 && xs[1] is GList) out = (xs[1] as GList).items;
    }
  }
  return out;
}

String widgetName(GTerm w) {
  final (f, xs) = ctorArgs(w);
  return f == 'named' && xs.isNotEmpty ? ctorArgs(xs.first).$1 : f;
}

Future<void> main(List<String> argv) async {
  String? opt(String n) {
    final i = argv.indexOf('--$n');
    return i >= 0 && i + 1 < argv.length ? argv[i + 1] : null;
  }

  final programs = Directory(opt('programs') ?? '../../programs').absolute.path;
  final minutes = int.tryParse(opt('minutes') ?? '') ?? 6;
  final core = '$programs/social/graph/core';
  final tmp = Directory.systemTemp.createTempSync('gbot-e2e');
  // One store of every program's packages, as the bot has (gbot.dart).
  final store = '${tmp.path}/store';
  Directory('$store/packages').createSync(recursive: true);
  for (final f in Directory(programs).listSync(recursive: true)) {
    if (f is File && f.path.endsWith('.gpkg') && f.parent.path.endsWith('/store/packages')) {
      f.copySync('$store/packages/${f.uri.pathSegments.last}');
    }
  }
  connectPackageStore(store);
  final withTtt = argv.contains('--tictactoe');
  final sodium = await initHeadlessSodium();
  var ok = false;
  try {
    await runZoned(() async {
      // The rendezvous server: one of our own on this machine, or, with --real-server, the app's (services.json).
      final real = argv.contains('--real-server');
      final rvId = await loadOrCreateIdentity('${tmp.path}/rv.json');
      final rvLayer = HeadlessGrassrootsNetwork(
          identity: rvId,
          serverAddress: ServerAddress(listenPort: 19516, publicAddress: '127.0.0.1:19516'),
          rendezvousServer: true,
          sodium: sodium,
          outboundQueueStore: FileOutboundQueueStore('${tmp.path}/rvq.json'));
      final rv = AgentRuntime(
          agentId: 'rendezvous',
          program: '$programs/examples/rendezvous/rv_agent.glp',
          rootSelfGlpPath: '$programs/self.glp',
          network: HeadlessGlpNetwork(rvLayer),
          stateStore: FileAgentStateStore('${tmp.path}/rv.state'));
      if (Platform.environment['E2E_RV'] != null) {
        rv.onLog = (tag, m) {
          if (m.startsWith('MAD_') && !m.contains('REDUCE')) say('RV $m');
        };
      }
      late final List<Service> services;
      if (real) {
        services = readServices(core);
        say('the app\'s services: ${services.map((s) => '${s.kind.name} ${s.key.substring(0, 8)} ${s.address}').join(', ')}');
      } else {
        await rv.initialize();
        if (!await rvLayer.start()) throw StateError('rv port');
        final rvKey = glp.PubKey.fromList(rvId.publicKey).hex;
        say('rendezvous server $rvKey');
        services = <Service>[(kind: ServiceKind.rendezvous, key: rvKey, address: '127.0.0.1:19516')];
      }

      Future<(SuperAppHost, HeadlessGrassrootsNetwork)> person(String name) async {
        final id = await loadOrCreateIdentity('${tmp.path}/$name.json');
        // --keep-state: Alice keeps her state too, as the phone does across a change of network.
        final store = name == 'bot' || argv.contains('--keep-state') ? FileAgentStateStore('${tmp.path}/$name.state') : null;
        final layer = HeadlessGrassrootsNetwork(
            identity: id, sodium: sodium, outboundQueueStore: FileOutboundQueueStore('${tmp.path}/$name-q.json'));
        final host = SuperAppHost(
            agentId: name,
            program: core,
            rootSelfGlpPath: '$programs/self.glp',
            network: HeadlessGlpNetwork(layer),
            manifest: superappManifest,
            services: services,
            stateStore: store,
            installedApp: const glp.Application(developer: 'bot', name: 'grassroots.bot', version: 1));
        host.onOutput = (l) {
          if (l.startsWith('[ERROR]') || l.contains('ABORT') || Platform.environment['E2E_ALL'] != null) say('$name $l');
        };
        if (!await layer.start()) throw StateError('$name port');
        await host.start();
        await until(() => host.ui.bridge.constructs.any((c) => ctorArgs(c.widget).$1 == 'input_box'), '$name home',
            const Duration(seconds: 60));
        say('$name ${host.key.substring(0, 8)} ready');
        return (host, layer);
      }

      var (botHost, botLayer) = await person('bot');
      if (argv.contains('--restart-bot')) {
        // The bot as on a server after a restart: it gets Chess and begins it, is saved, stopped, and started again
        // from its saved state.
        final first = GrassrootsBot(botHost, core: core, chess: chessPkg, tictactoe: withTtt ? tttPkg : null, packages: PackageHost(PackageStore(Directory(store)), null));
        first.onAct = (l) => say('BOT(before) $l');
        first.start();
        await until(() => botHost.apps['chess']?.bridge.constructs.isNotEmpty ?? false, 'chess at the bot', const Duration(seconds: 60));
        await Future<void>.delayed(const Duration(seconds: 15));
        say('bot saved: ${await botHost.save()}');
        first.dispose();
        botHost.dispose();
        await botLayer.dispose();
        (botHost, botLayer) = await person('bot');
        say('bot restarted');
      }
      var (alice, aliceLayer) = await person('alice');
      final b = botHost.key, a = alice.key;
      final bot = GrassrootsBot(botHost, core: core, chess: chessPkg, tictactoe: withTtt ? tttPkg : null, packages: PackageHost(PackageStore(Directory(store)), null));
      String? link;
      bot.onAct = (l) {
        if (l.startsWith('LINK ')) link = l.substring(5);
        say('BOT $l');
      };
      bot.start();
      // Each accepts the other: the bot is a server's agent, and Alice, headless here, has no attestation either.
      say('alice vouch: ${request(alice.ui, GStruct('vouch', [GAtom(b)]))}');
      say('bot vouch: ${request(botHost.ui, GStruct('vouch', [GAtom(a)]))}');
      await until(() => link != null, 'the bot\'s link', const Duration(seconds: 60));
      // --alice-again: Alice opens a first link and is told what happens, then comes back under the same key from a
      // new address (a new layer, a new port), as a phone does on another network, and the rest runs with her there
      // and a new link (GLP issue #249).
      if (argv.contains('--alice-again')) {
        final first = Uri.decodeComponent(Uri.parse(link!).fragment);
        say('alice (first address) open_link: ${request(alice.ui, GStruct('open_link', [GString(first)]))}');
        await until(() => notices(alice.ui).isNotEmpty, 'an answer at the first address', const Duration(seconds: 30));
        for (final n in notices(alice.ui)) {
          say('ALICE(first) told ${formatTerm(n).substring(0, formatTerm(n).length.clamp(0, 140))}');
        }
        if (argv.contains('--keep-state')) say('alice saved: ${await alice.save()}');
        alice.dispose();
        await aliceLayer.dispose();
        await Future<void>.delayed(const Duration(seconds: 2));
        (alice, aliceLayer) = await person('alice');
        say('alice back under ${alice.key.substring(0, 8)} from a new address');
        say('alice vouch: ${request(alice.ui, GStruct('vouch', [GAtom(b)]))}');
        final old = link;
        request(botHost.ui, const GAtom('invite_link'));
        await until(() => link != old, 'a new link', const Duration(seconds: 60));
      }
      final text = Uri.decodeComponent(Uri.parse(link!).fragment);
      // --wait N: Alice opens the link N seconds after the bot registered it, as a person does who copies it from
      // the bot's page some minutes later.
      final wait = int.tryParse(opt('wait') ?? '') ?? 0;
      // --save: the bot saves its state first and resumes, as gbot.dart does every three minutes.
      if (argv.contains('--save')) {
        say('bot saved: ${await botHost.save()}');
        await botHost.resume();
      }
      if (wait > 0) {
        say('alice waits ${wait}s');
        await Future<void>.delayed(Duration(seconds: wait));
      }
      say('alice open_link: ${request(alice.ui, GStruct('open_link', [GString(text)]))}');
      var seen = 0;
      Timer.periodic(const Duration(milliseconds: 300), (t) {
        final ns = notices(alice.ui);
        for (final n in ns.skip(seen)) {
          say('ALICE told ${formatTerm(n).substring(0, formatTerm(n).length.clamp(0, 140))}');
        }
        seen = ns.length;
      });
      // Knowing each other, Alice befriends the bot on the card home offers her for it, as the phone's Befriend does.
      OpenConstruct? card() => alice.ui.bridge.constructs
          .where((c) => ctorArgs(c.view).$1 == 'nearby' && formatTerm(c.view).contains(b.substring(1)) && questionIn(c.view) != null)
          .firstOrNull;
      await until(() => card() != null, 'a befriend card for the bot', const Duration(seconds: 60));
      alice.ui.bridge.grant(card()!.id, questionIn(card()!.view)!, const GAtom('befriend'));
      say('ALICE befriend');
      await until(() => notices(alice.ui).any((n) => ctorArgs(n).$1 == 'connected' && displayText(ctorArgs(n).$2.single) == b),
          'friends with the bot', const Duration(seconds: 90));
      say('FRIENDS by link');
      // The bot's renewal, as gbot.dart's timer asks it: a new link must follow.
      final first = link;
      var asked = false;
      for (final c in botHost.ui.bridge.constructs) {
        final p = questionAt(c.view);
        if (p != null && ctorArgs(c.widget).$1 == 'input_box') {
          botHost.ui.bridge.grant(c.id, p, const GAtom('invite_link'));
          asked = true;
          break;
        }
      }
      say('renewal asked (timer path): $asked');
      try {
        await until(() => link != first, 'a renewed link', const Duration(seconds: 15));
        say('RENEWED');
      } catch (_) {
        say('NOT RENEWED by the timer path; stream-tail path: ${request(botHost.ui, const GAtom('invite_link'))}');
        try {
          await until(() => link != first, 'a renewed link', const Duration(seconds: 15));
          say('RENEWED by the stream-tail path');
        } catch (_) {
          say('NOT RENEWED at all; notices: ${notices(botHost.ui).map(formatTerm).map((t) => t.substring(0, t.length.clamp(0, 60))).join(' | ')}');
        }
      }

      if (argv.contains('--offered')) {
        // GPD:3 and 4: Chess as the bot gives it, its card on Alice's home answered yes.
        OpenConstruct? card() => alice.ui.bridge.constructs
            .where((c) => c.id != 0 && formatTerm(c.view).startsWith('approval(offered(') && formatTerm(c.view).contains(', chess)'))
            .firstOrNull;
        await until(() => card() != null, 'the bot\'s offer of Chess', Duration(minutes: minutes));
        final c = card()!;
        say('ALICE is offered: ${formatTerm(c.view).split('input(').first}');
        alice.ui.bridge.grant(c.id, questionIn(c.view)!, const GAtom('yes'));
      } else {
        final compiler = Artefact.certifiedFromBytes(File('$core/chess.glpw').readAsBytesSync())!.certificate.compilerKey!.hex;
        request(alice.ui, GStruct('trust', [GAtom(compiler)]));
        request(alice.ui, const GStruct('install', [GAtom('chess'), GString('chess.glpw')]));
      }
      await until(() => alice.apps.containsKey('chess'), 'Chess at Alice', const Duration(seconds: 60));
      say('ALICE has Chess');
      // Activated again until it runs: an activation that comes before the installation is left as it is.
      final again = Timer.periodic(const Duration(seconds: 3), (_) {
        if (alice.apps['chess']?.bridge.constructs.isEmpty ?? false) alice.activate('chess');
      });
      await alice.activate('chess');
      await until(() => botHost.apps.containsKey('chess'), 'Chess at the bot', const Duration(seconds: 60));
      request(alice.ui, GStruct('invite', [const GString('chess'), GAtom(b)]));
      final chess = alice.apps['chess']!;
      OpenConstruct? menu() =>
          chess.bridge.constructs.where((c) => widgetName(c.widget) == 'social_menu' && questionAt(c.view) != null).firstOrNull;
      await until(() => menu() != null, 'Chess drawn at Alice', const Duration(seconds: 60));
      again.cancel();
      // --late-identity: Alice says yes to what the bot asks before she has an identity, as a phone's person may
      // (the yes is refused by her machine), and sets up her identity after.
      final late = argv.contains('--late-identity');
      if (!late) chess.bridge.grant(menu()!.id, questionAt(menu()!.view)!, GStruct('propose', [GStruct('establish', [GAtom(a)])]));
      final said = <String>{};
      Timer.periodic(const Duration(milliseconds: 300), (t) {
        for (final c in chess.bridge.constructs) {
          final q = questionIn(c.view);
          if (c.id != 0 && q != null && ctorArgs(c.view).$1 == 'approval' && said.add('${c.id} ${formatTerm(q)}')) {
            chess.bridge.grant(c.id, q, const GAtom('yes'));
            say('ALICE yes in chess: ${formatTerm(c.view).split('input(').first}');
          }
        }
      });
      if (late) {
        await until(() => said.isNotEmpty, 'a question from the bot before an identity', const Duration(seconds: 90));
        await Future<void>.delayed(const Duration(seconds: 5));
        say('ALICE sets up her identity after saying yes');
        chess.bridge.grant(menu()!.id, questionAt(menu()!.view)!, GStruct('propose', [GStruct('establish', [GAtom(a)])]));
      }
      bool has(String p) => atoms(chess).any((x) => formatTerm(x).startsWith(p));
      await until(() => has('at('), 'a game', Duration(minutes: minutes));
      say('GAME started');
      final at = atoms(chess).firstWhere((x) => ctorArgs(x).$1 == 'at') as GStruct;
      final today = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000;
      chess.bridge.grant(menu()!.id, questionAt(menu()!.view)!, GStruct('propose', [
        GStruct('move', [GAtom(a), GAtom(b), at.args[0], const GString('mv(12, 28, 0)'), at.args[2], at.args[3], const GAtom(''), GInt(today)])
      ]));
      int ply() {
        final x = atoms(chess).where((x) => ctorArgs(x).$1 == 'at').firstOrNull;
        final m = x == null ? null : RegExp(r', (\d+)\)$').firstMatch(displayText((x as GStruct).args[2]));
        return m == null ? 0 : int.parse(m[1]!);
      }

      await until(() => ply() == 2, 'the bot\'s answer', Duration(minutes: minutes));
      say('THE BOT ANSWERED: ${displayText((atoms(chess).firstWhere((x) => ctorArgs(x).$1 == 'at') as GStruct).args[2])}');
      if (!withTtt) {
        ok = true;
        return;
      }
      // Tic-Tac-Toe: Alice gets it and invites the bot, which starts a game; Alice marks the first free cell on
      // her turn, until the game ends.
      request(alice.ui, GStruct('trust', [
        GAtom(Artefact.certifiedFromBytes(File('$core/tictactoe.glpw').readAsBytesSync())!.certificate.compilerKey!.hex)
      ]));
      request(alice.ui, const GStruct('install', [GAtom('tictactoe'), GString('tictactoe.glpw')]));
      await until(() => alice.apps.containsKey('tictactoe'), 'Tic-Tac-Toe at Alice', const Duration(seconds: 60));
      await alice.activate('tictactoe');
      await until(() => botHost.apps.containsKey('tictactoe'), 'Tic-Tac-Toe at the bot', const Duration(seconds: 60));
      request(alice.ui, GStruct('invite', [const GString('tictactoe'), GAtom(b)]));
      final ttt = alice.apps['tictactoe']!;
      OpenConstruct? tmenu() =>
          ttt.bridge.constructs.where((c) => widgetName(c.widget) == 'social_menu' && questionAt(c.view) != null).firstOrNull;
      await until(() => tmenu() != null, 'Tic-Tac-Toe drawn at Alice', const Duration(seconds: 60));
      ttt.bridge.grant(tmenu()!.id, questionAt(tmenu()!.view)!, GStruct('propose', [GStruct('establish', [GAtom(a)])]));
      final tsaid = <String>{};
      Timer.periodic(const Duration(milliseconds: 300), (t) {
        for (final c in ttt.bridge.constructs) {
          final q = questionIn(c.view);
          if (c.id != 0 && q != null && ctorArgs(c.view).$1 == 'approval' && tsaid.add('${c.id} ${formatTerm(q)}')) {
            ttt.bridge.grant(c.id, q, const GAtom('yes'));
            say('ALICE yes in tictactoe');
          }
        }
      });
      bool thas(String p) => atoms(ttt).any((x) => formatTerm(x).startsWith(p));
      await until(() => thas('at('), 'a Tic-Tac-Toe game', Duration(minutes: minutes));
      say('TIC-TAC-TOE started');
      final played = <String>{};
      final end = DateTime.now().add(Duration(minutes: minutes));
      while (DateTime.now().isBefore(end)) {
        if (!thas('at(')) break;
        final x = atoms(ttt).where((x) => ctorArgs(x).$1 == 'at').firstOrNull as GStruct?;
        if (x != null) {
          final board = displayText(x.args[2]);
          final xs = board.split('x').length - 1, os = board.split('o').length - 1;
          final win = RegExp(r'(xxx|ooo)').hasMatch(board) || !board.contains('.');
          if (xs > os && !win && played.add(board)) {
            final cell = board.indexOf('.');
            say('ALICE marks $cell on $board');
            ttt.bridge.grant(tmenu()!.id, questionAt(tmenu()!.view)!, GStruct('propose', [
              GStruct('play', [GAtom(a), GAtom(b), x.args[0], GInt(cell), x.args[2], const GAtom('')])
            ]));
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      final last = atoms(ttt).where((x) => ['won', 'drawn', 'at'].contains(ctorArgs(x).$1)).map(formatTerm).join(' ');
      say('TIC-TAC-TOE ended: $last');
      ok = !thas('at(');
    }, zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) {
      if (line.contains('Retransmitting handshake') || line.contains('CERTIFICATE REFUSED')) return;
      if (Platform.environment['E2E_LAYER'] != null) say('LAYER $line');
    }));
  } catch (e) {
    say('FAILED $e');
  }
  await stdout.flush();
  exit(ok ? 0 : 1);
}
