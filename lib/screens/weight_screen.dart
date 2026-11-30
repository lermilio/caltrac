import 'package:caltrac/widgets/view_weight_widget.dart';
import 'package:flutter/material.dart';
import 'package:caltrac/services/firebase_functions.dart';
import 'package:cloud_functions/cloud_functions.dart';

typedef WeightEntrySaver =
    Future<void> Function({
      required String userId,
      required DateTime date,
      required double weight,
    });

class WeightScreen extends StatefulWidget {
  const WeightScreen({
    super.key,
    this.saveWeight = logWeightToFirebase,
    this.loadWeights,
  });

  // Defaults use Firebase; tests can supply local callbacks.
  final WeightEntrySaver saveWeight;
  final Future<List<Map<String, dynamic>>> Function()? loadWeights;

  @override
  State<WeightScreen> createState() => _WeightScreenState();
}

class _WeightScreenState extends State<WeightScreen> {
  final GlobalKey<ViewWeightWidgetState> _weightKey =
      GlobalKey<ViewWeightWidgetState>();
  bool _isSaving = false;

  // Controllers for text inputs
  final TextEditingController _controllerWeight = TextEditingController();
  final TextEditingController _controllerDate = TextEditingController(
    text: DateTime.now().toIso8601String().split('T').first, // Default to today
  );

  // Submits the entered weight and date to Firebase
  Future<void> _submitInput() async {
    if (_isSaving) return;
    final weightInput = _controllerWeight.text.trim();
    final dateInput = _controllerDate.text.trim();
    final currentUserUid = 'e2aPNbtabDSQZVcoRyCIS549reh2'; // Hardcoded UID

    // Validate inputs
    if (weightInput.isEmpty || dateInput.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill in both fields')),
      );
      return;
    }

    // Validate date format
    final parsedDate = dateInput.isNotEmpty
        ? DateTime.tryParse(dateInput)
        : DateTime.now();
    if (parsedDate == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Invalid date format')));
      return;
    }

    // Validate weight format
    if (!isNumeric(weightInput)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Weight must be a number')));
      return;
    }

    // Attempt to log weight
    setState(() => _isSaving = true);
    try {
      await widget.saveWeight(
        userId: currentUserUid,
        date: parsedDate,
        weight: double.parse(weightInput),
      );
      if (!mounted) return;
      _weightKey.currentState?.reloadForDate(parsedDate);
      setState(() {
        _controllerWeight.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Weight logged successfully ✅')),
      );
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      if (e.code == 'already-exists') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ Weight already logged for that date'),
          ),
        );
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: ${e.message}')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Unexpected error: $e')));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    _controllerWeight.dispose();
    _controllerDate.dispose();
    super.dispose();
  }

  // Checks if a string is numeric (integer or decimal)
  bool isNumeric(String input) {
    if (input.isEmpty) return false;
    if (int.tryParse(input) != null) return true;
    if (double.tryParse(input) != null) return true;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 20),

          // Header
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 30),
            child: Text(
              'Enter Weight',
              textAlign: TextAlign.left,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),

          // Weight input
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 10),
            child: TextField(
              controller: _controllerWeight,
              enabled: !_isSaving,
              decoration: const InputDecoration(
                labelText: 'e.g "160"',
                border: OutlineInputBorder(),
                labelStyle: TextStyle(fontSize: 10),
              ),
            ),
          ),

          // Date input
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: TextField(
              controller: _controllerDate,
              enabled: !_isSaving,
              decoration: const InputDecoration(
                labelText: 'YYYY-MM-DD',
                border: OutlineInputBorder(),
                labelStyle: TextStyle(fontSize: 10),
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Submit button
          Center(
            child: FloatingActionButton.extended(
              onPressed: _isSaving ? null : _submitInput,
              backgroundColor: Colors.blue[300],
              label: Text(_isSaving ? 'Saving…' : '          Add          '),
            ),
          ),

          const SizedBox(height: 30),

          // Display list of logged weights
          Expanded(
            child: ViewWeightWidget(
              key: _weightKey,
              loadWeights: widget.loadWeights,
            ),
          ),
        ],
      ),
    );
  }
}
