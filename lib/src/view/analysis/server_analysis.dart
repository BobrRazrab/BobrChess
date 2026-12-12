import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lichess_mobile/src/model/analysis/analysis_preferences.dart';
import 'package:lichess_mobile/src/model/auth/auth_controller.dart';
import 'package:lichess_mobile/src/model/common/node.dart';
import 'package:lichess_mobile/src/model/game/player.dart';
import 'package:lichess_mobile/src/model/user/user.dart';
import 'package:lichess_mobile/src/service/server_analysis_service.dart';
import 'package:lichess_mobile/src/utils/l10n_context.dart';
import 'package:lichess_mobile/src/widgets/acpl_chart.dart';
import 'package:lichess_mobile/src/widgets/feedback.dart';
import 'package:lichess_mobile/src/widgets/game_summary_table.dart';
import 'package:material_ui/material_ui.dart';

class const MoveClassificationSummary({required final ViewRoot root, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const categories = [
      (symbol: '!!', label: 'Brilliant', nag: 3, color: Colors.teal),
      (symbol: '!', label: 'Great', nag: 1, color: Colors.lightGreen),
      (symbol: '?!', label: 'Inaccuracy', nag: 6, color: Colors.orange),
      (symbol: '?', label: 'Mistake', nag: 2, color: Colors.red),
      (symbol: '??', label: 'Blunder', nag: 4, color: Colors.deepOrange),
    ];
    final counts = <int, int>{
      for (final category in categories)
        category.nag: root.mainline
            .where((branch) => branch.nags?.contains(category.nag) == true)
            .length,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 12.0, 12.0, 4.0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ColorScheme.of(context).surfaceContainer,
          borderRadius: BorderRadius.circular(10.0),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 8.0),
          child: Row(
            children: [
              for (final category in categories)
                Expanded(
                  child: Semantics(
                    label: '${category.label}: ${counts[category.nag]}',
                    child: Tooltip(
                      message: category.label,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            category.symbol,
                            style: TextStyle(
                              color: category.color,
                              fontWeight: FontWeight.bold,
                              fontSize: 14.0,
                            ),
                          ),
                          Text(
                            '${counts[category.nag]}',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.0),
                          ),
                          Text(
                            category.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 9.0),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class const ServerAnalysisSummary({
  required final ServerAnalysisSource? serverAnalysisSource,
  required final PlayersAnalysis? playersAnalysis,
  required final IMap<String, String> pgnHeaders,
  required final AcplChartParams? acplChartParams,
  required final Future<void> Function() onRequestServerAnalysis,
  final LightUser? whiteUser,
  final LightUser? blackUser,
  super.key,
}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final analysisPrefs = ref.watch(analysisPreferencesProvider);

    final currentGameAnalysis = ref.watch(currentAnalysisProvider);

    final serverAnalysisAllowed = serverAnalysisSource != null;
    if (analysisPrefs.enableServerAnalysis == false || !serverAnalysisAllowed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          child: Column(
            mainAxisSize: MainAxisSize.max,
            children: [
              const Spacer(),
              Text(context.l10n.computerAnalysisDisabled),
              if (serverAnalysisAllowed)
                FilledButton.tonal(
                  onPressed: () {
                    ref.read(analysisPreferencesProvider.notifier).toggleServerAnalysis();
                  },
                  child: Text(context.l10n.enable),
                ),
              const Spacer(),
            ],
          ),
        ),
      );
    }

    return playersAnalysis != null
        ? ListView(
            children: [
              if (serverAnalysisSource == currentGameAnalysis)
                const Padding(
                  padding: EdgeInsets.only(top: 16.0),
                  child: WaitingForServerAnalysis(),
                ),

              if (acplChartParams != null) AcplChart(params: acplChartParams!),
              GameSummaryTable(
                pgnHeaders: pgnHeaders,
                playersAnalysis: playersAnalysis!,
                whiteUser: whiteUser,
                blackUser: blackUser,
              ),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(),
              if (currentGameAnalysis == serverAnalysisSource)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 16.0),
                    child: WaitingForServerAnalysis(),
                  ),
                )
              else
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16.0),
                    child: Builder(
                      builder: (context) {
                        Future<void>? pendingRequest;
                        return StatefulBuilder(
                          builder: (context, setState) {
                            return FutureBuilder<void>(
                              future: pendingRequest,
                              builder: (context, snapshot) {
                                return FilledButton.tonal(
                                  onPressed: ref.watch(authControllerProvider) == null
                                      ? () {
                                          showSnackBar(
                                            context,
                                            context.l10n.youNeedAnAccountToDoThat,
                                          );
                                        }
                                      : snapshot.connectionState == ConnectionState.waiting
                                      ? null
                                      : () {
                                          setState(() {
                                            pendingRequest = onRequestServerAnalysis().catchError((
                                              Object e,
                                            ) {
                                              if (context.mounted) {
                                                showSnackBar(
                                                  context,
                                                  e.toString(),
                                                  type: SnackBarType.error,
                                                );
                                              }
                                            });
                                          });
                                        },
                                  child: Text(context.l10n.requestAComputerAnalysis),
                                );
                              },
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              const Spacer(),
            ],
          );
  }
}

class const WaitingForServerAnalysis({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.max,
      children: [
        Image.asset('assets/images/stockfish/icon.webp', width: 30, height: 30),
        const SizedBox(width: 8.0),
        Text(context.l10n.waitingForAnalysis),
        const SizedBox(width: 8.0),
        const CircularProgressIndicator.adaptive(),
      ],
    );
  }
}
