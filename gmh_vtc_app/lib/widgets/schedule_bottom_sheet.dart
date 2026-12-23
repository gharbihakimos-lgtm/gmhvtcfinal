import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';
import '../models/route_info.dart';
import '../models/place.dart';
import '../services/pricing_service.dart';

class ScheduleRideBottomSheet extends StatefulWidget {
  final RouteInfo routeInfo;
  final Place departure;
  final Place destination;
  final VehicleOption selectedVehicle;
  final Function(DateTime scheduledAt) onScheduleConfirm;
  final VoidCallback onCancel;
  final String paymentMethod;
  final VoidCallback onPaymentTap;

  const ScheduleRideBottomSheet({
    super.key,
    required this.routeInfo,
    required this.departure,
    required this.destination,
    required this.selectedVehicle,
    required this.onScheduleConfirm,
    required this.onCancel,
    required this.paymentMethod,
    required this.onPaymentTap,
  });

  @override
  State<ScheduleRideBottomSheet> createState() => _ScheduleRideBottomSheetState();
}

class _ScheduleRideBottomSheetState extends State<ScheduleRideBottomSheet> {
  late List<DateTime> _days;
  int _selectedDayIndex = 0;
  String _selectedCategory = 'Matin';
  String? _selectedTimeSlot;
  TimeOfDay? _customTime;

  final List<String> _categories = ['Matin', 'Après-midi', 'Soirée', 'Nuit'];

  @override
  void initState() {
    super.initState();
    // Générer les 7 prochains jours
    _days = List.generate(7, (i) => DateTime.now().add(Duration(days: i)));
    // Déterminer la catégorie initiale en fonction de l'heure actuelle
    final hour = DateTime.now().hour;
    if (hour >= 6 && hour < 12) {
      _selectedCategory = 'Matin';
    } else if (hour >= 12 && hour < 18) {
      _selectedCategory = 'Après-midi';
    } else if (hour >= 18 && hour < 24) {
      _selectedCategory = 'Soirée';
    } else {
      _selectedCategory = 'Nuit';
    }
  }

  List<String> _getSlotsForCategory(DateTime day, String category) {
    int startHour = 0;
    int endHour = 6;
    if (category == 'Matin') {
      startHour = 6;
      endHour = 12;
    } else if (category == 'Après-midi') {
      startHour = 12;
      endHour = 18;
    } else if (category == 'Soirée') {
      startHour = 18;
      endHour = 24;
    } else {
      startHour = 0;
      endHour = 6;
    }

    final slots = <String>[];
    final now = DateTime.now();
    final isToday = day.year == now.year && day.month == now.month && day.day == now.day;

    for (int h = startHour; h < endHour; h++) {
      for (int m = 0; m < 60; m += 15) {
        final slotTime = DateTime(day.year, day.month, day.day, h, m);
        // Si c'est aujourd'hui, le créneau doit être au moins 30 minutes dans le futur
        if (isToday) {
          if (slotTime.isBefore(now.add(const Duration(minutes: 30)))) {
            continue;
          }
        }
        slots.add('${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}');
      }
    }
    return slots;
  }

  void _onConfirmPressed() {
    final selectedDay = _days[_selectedDayIndex];
    int hour = 0;
    int minute = 0;

    if (_customTime != null) {
      hour = _customTime!.hour;
      minute = _customTime!.minute;
    } else if (_selectedTimeSlot != null) {
      final parts = _selectedTimeSlot!.split(':');
      hour = int.parse(parts[0]);
      minute = int.parse(parts[1]);
    } else {
      // Aucun créneau sélectionné
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Veuillez sélectionner un créneau horaire'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final scheduledDateTime = DateTime(
      selectedDay.year,
      selectedDay.month,
      selectedDay.day,
      hour,
      minute,
    );

    final now = DateTime.now();
    if (scheduledDateTime.isBefore(now.add(const Duration(minutes: 30)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('La course doit être programmée au moins 30 minutes à l\'avance'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    widget.onScheduleConfirm(scheduledDateTime);
  }

  Future<void> _pickCustomTime() async {
    final now = DateTime.now();
    final selectedDay = _days[_selectedDayIndex];
    final isToday = selectedDay.year == now.year && selectedDay.month == now.month && selectedDay.day == now.day;
    
    final initialHour = isToday ? now.hour + 1 : 12;
    
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initialHour, minute: 0),
      helpText: 'Heure précise de réservation',
      cancelText: 'Annuler',
      confirmText: 'Valider',
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: ColorScheme.fromSeed(
            seedColor: context.primary,
            brightness: context.isDark ? Brightness.dark : Brightness.light,
          ),
        ),
        child: child!,
      ),
    );

    if (time != null) {
      setState(() {
        _customTime = time;
        _selectedTimeSlot = null; // Désélectionner les slots prédéfinis
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom > 0
        ? MediaQuery.of(context).padding.bottom
        : 20.0;

    final selectedDay = _days[_selectedDayIndex];
    final slots = _getSlotsForCategory(selectedDay, _selectedCategory);

    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppTheme.radiusXl)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(context.isDark ? 130 : 20),
            blurRadius: 25,
            offset: const Offset(0, -8),
          ),
        ],
        border: Border(
          top: BorderSide(color: context.divider, width: 0.5),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle & Close
          Stack(
            alignment: Alignment.center,
            children: [
              const SizedBox(width: double.infinity, height: 36),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Positioned(
                right: 16,
                child: GestureDetector(
                  onTap: widget.onCancel,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: context.divider.withAlpha(50),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.close, size: 16, color: context.textSecondary),
                  ),
                ),
              ),
            ],
          ),

          // Header Title
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Icon(Icons.calendar_month, color: context.primary, size: 24),
                const SizedBox(width: 10),
                Text(
                  'Planifier une course',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: context.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 📅 Date Selection Ribbon (Horizontal Calendar Strip)
          SizedBox(
            height: 80,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _days.length,
              itemBuilder: (context, index) {
                final day = _days[index];
                final isSelected = index == _selectedDayIndex;
                final isToday = index == 0;
                
                final dayName = isToday ? 'Auj.' : DateFormat('E', 'fr_FR').format(day);
                final dayNum = DateFormat('d').format(day);
                final monthName = DateFormat('MMM', 'fr_FR').format(day).replaceAll('.', '');

                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedDayIndex = index;
                      _selectedTimeSlot = null; // Réinitialiser le créneau
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    width: 65,
                    margin: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(
                      color: isSelected ? context.primary : context.bg,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      border: Border.all(
                        color: isSelected ? context.primary : context.divider,
                        width: isSelected ? 1.5 : 1.0,
                      ),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: context.primary.withAlpha(60),
                                blurRadius: 8,
                                offset: const Offset(0, 4),
                              )
                            ]
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          dayName.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: isSelected ? context.surface : context.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          dayNum,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: isSelected ? context.surface : context.textPrimary,
                          ),
                        ),
                        Text(
                          monthName,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: isSelected ? context.surface.withAlpha(200) : context.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),

          // 🕒 Time Categories Scroll
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: _categories.map((category) {
                final isSelected = _selectedCategory == category;
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedCategory = category;
                    });
                  },
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected ? context.primary.withAlpha(20) : Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isSelected ? context.primary : context.divider,
                        width: 1,
                      ),
                    ),
                    child: Text(
                      category,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        color: isSelected ? context.primary : context.textSecondary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 16),

          // 🔢 Time Slots Grid or Custom Time Slot
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Créneaux disponibles',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: context.textPrimary,
                  ),
                ),
                GestureDetector(
                  onTap: _pickCustomTime,
                  child: Row(
                    children: [
                      Icon(Icons.edit_calendar, size: 16, color: context.primary),
                      const SizedBox(width: 4),
                      Text(
                        'Heure précise...',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: context.primary,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Slots container
          Container(
            height: 120,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _customTime != null
                ? Center(
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: context.primary.withAlpha(15),
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                        border: Border.all(color: context.primary, width: 1.5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.alarm, color: context.primary),
                          const SizedBox(width: 10),
                          Text(
                            'Réservé à ${_customTime!.format(context)}',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: context.primary,
                            ),
                          ),
                          const SizedBox(width: 16),
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _customTime = null;
                              });
                            },
                            child: const Icon(Icons.cancel, color: Colors.red, size: 20),
                          ),
                        ],
                      ),
                    ),
                  )
                : slots.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.info_outline, color: context.textSecondary.withAlpha(120), size: 32),
                            const SizedBox(height: 8),
                            Text(
                              'Aucun créneau disponible pour cette période',
                              style: TextStyle(color: context.textSecondary, fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              'Essayez une autre période ou un autre jour.',
                              style: TextStyle(color: context.textSecondary.withAlpha(150), fontSize: 11),
                            ),
                          ],
                        ),
                      )
                    : GridView.builder(
                        physics: const BouncingScrollPhysics(),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 2.2,
                        ),
                        itemCount: slots.length,
                        itemBuilder: (context, index) {
                          final slot = slots[index];
                          final isSelected = _selectedTimeSlot == slot;
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedTimeSlot = slot;
                                _customTime = null; // Annuler la sélection manuelle
                              });
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isSelected ? context.primary : context.bg,
                                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                border: Border.all(
                                  color: isSelected ? context.primary : context.divider,
                                  width: isSelected ? 1.5 : 1.0,
                                ),
                              ),
                              child: Text(
                                slot,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                                  color: isSelected ? context.surface : context.textPrimary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
          const SizedBox(height: 16),

          // Vehicle recap & rules
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.divider.withAlpha(20),
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              child: Row(
                children: [
                  Icon(Icons.info, size: 16, color: context.textSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Une voiture premium (${widget.selectedVehicle.name}) vous sera affectée pour ce trajet.',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Payment Method
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Builder(
              builder: (context) {
                final isGroupCashOnly = widget.selectedVehicle.id == 'group';
                final displayedMethod =
                    isGroupCashOnly ? 'Espèces' : widget.paymentMethod;
                return GestureDetector(
                  onTap: isGroupCashOnly ? null : widget.onPaymentTap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: context.divider.withAlpha(20),
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          displayedMethod == 'Apple Pay' ? Icons.apple :
                          displayedMethod == 'Google Pay' ? Icons.g_mobiledata :
                          displayedMethod == 'Espèces' ? Icons.payments_outlined :
                          Icons.credit_card,
                          size: 20,
                          color: context.textPrimary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isGroupCashOnly
                                ? 'Espèces (obligatoire pour Groupe)'
                                : displayedMethod,
                            style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (!isGroupCashOnly)
                          Icon(Icons.chevron_right, size: 18, color: context.textSecondary)
                        else
                          Icon(Icons.lock_outline, size: 16, color: context.textSecondary),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),

          // Confirm button
          Padding(
            padding: EdgeInsets.only(left: 20, right: 20, bottom: bottomPadding),
            child: ElevatedButton(
              onPressed: _onConfirmPressed,
              style: ElevatedButton.styleFrom(
                backgroundColor: context.primary,
                foregroundColor: context.surface,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                ),
                elevation: 0,
                minimumSize: const Size(double.infinity, 54),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle_outline, color: context.surface),
                  const SizedBox(width: 10),
                  const Text(
                    'CONFIRMER LA PLANIFICATION',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
