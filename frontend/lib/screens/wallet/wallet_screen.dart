import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../../providers/wallet_provider.dart';
import '../../widgets/aero/aero_background.dart';
import '../../widgets/aero/glass_panel.dart';
import '../../widgets/aero/energy_orb_button.dart';
import '../../widgets/reload_on_reconnect.dart';
import 'package:flutter/services.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> with ReloadOnReconnect {
  @override
  void onReconnect() => context.read<WalletProvider>().load();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<WalletProvider>().load());
  }

  Future<void> _showTopUpSheet() async {
    final amount = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const _TopUpSheet(),
    );
    if (amount == null || !mounted) return;
    final wallet = context.read<WalletProvider>();
    final ok = await wallet.topUp(amount.toDouble());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Added ₹$amount to wallet' : (wallet.error ?? 'Top-up failed'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wallet = context.watch<WalletProvider>();

    return Scaffold(
      appBar: AppBar(title: const Text('Wallet')),
      body: AeroBackground(
        bubbleCount: 3,
        child: RefreshIndicator(
          onRefresh: () => context.read<WalletProvider>().load(),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: AppColors.orbGradient,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [BoxShadow(color: AppColors.skyBlue.withValues(alpha: 0.4), blurRadius: 26, offset: const Offset(0, 10))],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Available balance', style: GoogleFonts.nunitoSans(color: Colors.white70, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(
                      '₹${wallet.balance.toStringAsFixed(2)}',
                      style: GoogleFonts.baloo2(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800),
                    ),
                    if (wallet.heldForBookings > 0)
                      Text(
                        '₹${wallet.heldForBookings.toStringAsFixed(2)} of this is held for bookings',
                        style: GoogleFonts.nunitoSans(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 12.5),
                      ),
                    const SizedBox(height: 18),
                    EnergyOrbButton(
                      label: 'Add money',
                      icon: Icons.add_rounded,
                      width: double.infinity,
                      green: true,
                      onPressed: _showTopUpSheet,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Text('Recent activity', style: GoogleFonts.baloo2(fontWeight: FontWeight.w700, fontSize: 17, color: AppColors.deepAzure)),
              const SizedBox(height: 12),
              if (wallet.isLoading)
                const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.skyBlue)))
              else if (wallet.transactions.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text('No transactions yet', style: GoogleFonts.nunitoSans(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                )
              else
                ...wallet.transactions.take(10).map((tx) {
                  final isCredit = tx.type == 'topup' || tx.type == 'refund';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: GlassPanel(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      radius: 20,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: isCredit ? AppColors.chromeMist : AppColors.leafPale,
                          child: Icon(
                            isCredit ? Icons.arrow_downward_rounded : Icons.bolt_rounded,
                            color: isCredit ? AppColors.skyBlue : AppColors.leafDark,
                          ),
                        ),
                        title: Text(_txLabel(tx.type), style: GoogleFonts.nunitoSans(fontWeight: FontWeight.w700)),
                        subtitle: Text(DateFormat('MMM d, h:mm a').format(tx.createdAt), style: GoogleFonts.nunitoSans(fontSize: 12.5)),
                        trailing: Text(
                          '${isCredit ? '+' : '-'}₹${tx.amount.toStringAsFixed(0)}',
                          style: GoogleFonts.baloo2(
                            color: isCredit ? AppColors.success : AppColors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  String _txLabel(String type) {
    switch (type) {
      case 'topup':
        return 'Wallet top-up';
      case 'charge_debit':
        return 'Charging session';
      case 'refund':
        return 'Refund';
      case 'battery_swap':
        return 'Battery swap';
      case 'no_show_fee':
        return 'Missed booking fee';
      default:
        return type;
    }
  }
}

/// Preset amounts or a typed one. Closes with the amount in whole rupees.
class _TopUpSheet extends StatefulWidget {
  const _TopUpSheet();

  @override
  State<_TopUpSheet> createState() => _TopUpSheetState();
}

class _TopUpSheetState extends State<_TopUpSheet> {
  static const _presets = [200, 500, 1000, 2000];
  static const _most = 100000;

  final _custom = TextEditingController();
  int? _preset;

  int? get _amount {
    final typed = int.tryParse(_custom.text);
    if (typed == null) return _preset;
    return typed >= 1 && typed <= _most ? typed : null;
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amount = _amount;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: AppColors.chromeMist,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Add money to wallet', style: GoogleFonts.baloo2(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.deepAzure)),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: _presets.map((a) {
                  final selected = _preset == a;
                  return ChoiceChip(
                    label: Text('₹$a'),
                    selected: selected,
                    onSelected: (_) => setState(() {
                      _preset = a;
                      _custom.clear();
                    }),
                    selectedColor: AppColors.skyBlue,
                    labelStyle: GoogleFonts.nunitoSans(color: selected ? Colors.white : AppColors.deepAzure, fontWeight: FontWeight.w700),
                    backgroundColor: Colors.white,
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _custom,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                onChanged: (_) => setState(() => _preset = null),
                decoration: InputDecoration(
                  labelText: 'Or enter an amount',
                  prefixText: '₹ ',
                  errorText: _custom.text.isNotEmpty && amount == null ? 'Enter from ₹1 to ₹1,00,000' : null,
                ),
              ),
              const SizedBox(height: 24),
              EnergyOrbButton(
                label: amount == null ? 'Add money' : 'Add ₹$amount',
                icon: Icons.add_rounded,
                green: true,
                width: double.infinity,
                onPressed: amount == null ? null : () => Navigator.pop(context, amount),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
