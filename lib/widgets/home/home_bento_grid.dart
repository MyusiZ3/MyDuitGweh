import 'package:flutter/material.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_theme.dart';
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
    final cardBg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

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
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: borderColor,
                    width: 0.8,
                  ),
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
                        height: 0.8,
                        color: borderColor,
                      ),
                      const SizedBox(height: 16),
                    ],
                    HomeObserverCard(
                      netWorth: widget.netWorth,
                      monthlyIncome: totalMonthlyIncome,
                      monthlyExpense: totalMonthlySpent,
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

