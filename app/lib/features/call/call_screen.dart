// The call screen: ringing, in call, and the end state.
//
// Same language as the rest of the app: the cream ground, the mint for going
// ahead, the clay for stopping. Every control here does something: mute mutes
// the microphone, the speaker button moves the audio, end ends the call. There
// is no button drawn for a feature the app does not have.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/call/call_controller.dart';
import '../../core/call/call_signals.dart';
import '../../core/l10n/strings.dart';
import '../../core/state/app_controller.dart';
import '../../core/theme/theme.dart';

class CallScreen extends ConsumerWidget {
  const CallScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    final calls = state.services?.calls;
    if (calls == null) {
      return Scaffold(backgroundColor: nabdCream, body: const SizedBox.shrink());
    }
    return ListenableBuilder(
      listenable: calls,
      builder: (BuildContext context, Widget? _) => _CallBody(call: calls.state, l10n: l10n, calls: calls),
    );
  }
}

class _CallBody extends StatelessWidget {
  const _CallBody({required this.call, required this.l10n, required this.calls});

  final CallUiState call;
  final L10n l10n;
  final CallController calls;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final ground = dark ? theme.colorScheme.surface : nabdCream;
    final ink = dark ? theme.colorScheme.onSurface : const Color(0xFF1B1A17);
    final subtle = dark ? theme.colorScheme.onSurfaceVariant : const Color(0xFF6E6A5F);
    final ended = call.phase == CallPhase.ended;
    final connected = call.phase == CallPhase.connected;
    final incomingRinging = call.incoming && call.phase == CallPhase.ringing;

    return Scaffold(
      backgroundColor: ground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: Column(
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(Icons.graphic_eq, size: 18, color: dark ? nabdMint : nabdMintInk),
                  const SizedBox(width: 8),
                  Text(
                    l10n.call,
                    style: TextStyle(
                      fontSize: 13,
                      letterSpacing: 1.6,
                      color: dark ? nabdMint : nabdMintInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              _Pulse(active: incomingRinging || call.phase == CallPhase.dialing, child: _Avatar(name: call.peerName, dark: dark)),
              const SizedBox(height: 26),
              Text(
                call.peerName.isEmpty ? l10n.call : call.peerName,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: ink),
              ),
              const SizedBox(height: 10),
              Text(
                _status(l10n, call),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: connected ? nabdMintInk : subtle),
              ),
              if (call.error != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  call.error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: theme.colorScheme.error),
                ),
              ],
              if (call.phase == CallPhase.dialing || call.phase == CallPhase.connecting) ...<Widget>[
                const SizedBox(height: 18),
                Text(
                  call.relayed ? l10n.callTurnOn : l10n.callNoTurn,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: subtle, height: 1.5),
                ),
              ],
              const Spacer(),
              if (ended)
                _RoundButton(
                  label: l10n.callClose,
                  icon: Icons.close,
                  color: nabdMint,
                  ink: nabdMintInk,
                  onTap: () {
                    calls.dismiss();
                    Navigator.of(context).maybePop();
                  },
                )
              else if (incomingRinging)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: <Widget>[
                    _RoundButton(
                      label: l10n.callDecline,
                      icon: Icons.call_end,
                      color: nabdClay,
                      ink: Colors.white,
                      onTap: () => calls.decline(),
                    ),
                    _RoundButton(
                      label: l10n.callAccept,
                      icon: Icons.call,
                      color: nabdMint,
                      ink: nabdMintInk,
                      onTap: () => calls.accept(),
                    ),
                  ],
                )
              else if (call.phase == CallPhase.dialing)
                _RoundButton(
                  label: l10n.callEnd,
                  icon: Icons.call_end,
                  color: nabdClay,
                  ink: Colors.white,
                  onTap: () => calls.hangUp(),
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: <Widget>[
                    _RoundButton(
                      label: call.muted ? l10n.callUnmute : l10n.callMute,
                      icon: call.muted ? Icons.mic_off : Icons.mic,
                      color: call.muted ? nabdMint : (dark ? theme.colorScheme.surfaceContainerHigh : Colors.white),
                      ink: call.muted ? nabdMintInk : ink,
                      onTap: () => calls.toggleMute(),
                    ),
                    _RoundButton(
                      label: l10n.callEnd,
                      icon: Icons.call_end,
                      color: nabdClay,
                      ink: Colors.white,
                      onTap: () => calls.hangUp(),
                    ),
                    _RoundButton(
                      label: l10n.callSpeaker,
                      icon: call.speaker ? Icons.volume_up : Icons.volume_down,
                      color: call.speaker ? nabdMint : (dark ? theme.colorScheme.surfaceContainerHigh : Colors.white),
                      ink: call.speaker ? nabdMintInk : ink,
                      onTap: () => calls.toggleSpeaker(),
                    ),
                  ],
                ),
              const SizedBox(height: 26),
            ],
          ),
        ),
      ),
    );
  }

  String _status(L10n l10n, CallUiState call) {
    switch (call.phase) {
      case CallPhase.idle:
        return '';
      case CallPhase.dialing:
        return l10n.callRinging;
      case CallPhase.ringing:
        return l10n.callIncoming;
      case CallPhase.connecting:
        return l10n.callConnecting;
      case CallPhase.connected:
        return '${l10n.callConnected} · ${_clock(call.duration)}';
      case CallPhase.ended:
        final head = switch (call.reason) {
          CallEndReason.missed => l10n.callReasonMissed,
          CallEndReason.declined => l10n.callReasonDeclined,
          CallEndReason.failed => l10n.callReasonFailed,
          _ => l10n.callReasonHangup,
        };
        return call.duration.inSeconds > 0 ? '$head · ${_clock(call.duration)}' : head;
    }
  }

  static String _clock(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.dark});

  final String name;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim().characters.first;
    return Container(
      width: 132,
      height: 132,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: dark ? nabdMintInk : nabdMint,
      ),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(fontSize: 48, fontWeight: FontWeight.w600, color: dark ? Colors.white : nabdMintInk),
      ),
    );
  }
}

/// A slow ring behind the avatar while the call is trying to reach someone. It
/// is drawn from real widgets, not an image, and it stops the moment the call
/// connects.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _Pulse old) {
    super.didUpdateWidget(old);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final t = _controller.value;
        return Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (widget.active)
              Container(
                width: 132 + 56 * t,
                height: 132 + 56 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: nabdMintInk.withValues(alpha: 0.25 * (1 - t)), width: 2),
                ),
              ),
            child ?? const SizedBox.shrink(),
          ],
        );
      },
      child: widget.child,
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.ink,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: 68,
          height: 68,
          child: Material(
            color: color,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Icon(icon, color: ink, size: 28),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: TextStyle(fontSize: 12.5, color: ink)),
      ],
    );
  }
}
