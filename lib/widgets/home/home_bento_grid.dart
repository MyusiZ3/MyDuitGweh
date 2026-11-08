import 'package:flutter/material.dart';
import '../../services/firestore_service.dart';
import 'home_budget_tracker.dart';
import 'home_observer_card.dart';

class HomeBentoGrid extends StatefulWidget {
  final String uid;
  final double monthlyBudget;
  final double netWorth;
  final FirestoreService firestoreService;

  const HomeBentoGrid({
    super.key,
    required this.uid,
    required this.monthlyBudget,
    required this.netWorth,
    required this.firestoreService,
  });

  @override
  State<HomeBentoGrid> createState() => _HomeBentoGridState();
}

class _HomeBentoGridState extends State<HomeBentoGrid> {
  late Stream<double> _monthlyExpenseStream;
  late Stream<double> _monthlyIncomeStream;

  @override
  void initState() {
    super.initState();
    _initStreams();
  }

  @override
  void didUpdateWidget(covariant HomeBentoGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _initStreams();
    }
  }

  void _initStreams() {
    _monthlyExpenseStream =
        widget.firestoreService.getMonthlyExpenseStream(widget.uid);
    _monthlyIncomeStream =
        widget.firestoreService.getMonthlyIncomeStream(widget.uid);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1C1C22) : Colors.white;

    return StreamBuilder<double>(
      stream: _monthlyExpenseStream,
      builder: (context, monthlySnapshot) {
        final totalMonthlySpent = monthlySnapshot.data ?? 0.0;

        return StreamBuilder<double>(
          stream: _monthlyIncomeStream,
          builder: (context, incomeSnapshot) {
            final totalMonthlyIncome = incomeSnapshot.data ?? 0.0;
            final hasBudget = widget.monthlyBudget > 0;

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withOpacity(0.06)
                        : Colors.black.withOpacity(0.04),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(isDark ? 0.25 : 0.04),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasBudget) ...[
                      HomeBudgetTracker(
                        monthlyBudget: widget.monthlyBudget,
                        totalExpense: totalMonthlySpent,
                        isEmbedded: true,
                      ),
                      const SizedBox(height: 16),
                      Container(
                        height: 1,
                        color: isDark
                            ? Colors.white.withOpacity(0.06)
                            : Colors.black.withOpacity(0.05),
                      ),
                      const SizedBox(height: 16),
                    ],
                    HomeObserverCard(
                      netWorth: widget.netWorth,
                      monthlyIncome: totalMonthlyIncome,
                      isEmbedded: true,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

