import 'package:flutter/material.dart';
import 'package:hourx_app/features/address/address_form_page.dart';

/// The address entry route shares the real map and manual address form.
/// This keeps pin selection and the saved contact details in one route.
class AddressMapPage extends StatelessWidget {
  const AddressMapPage({super.key});

  @override
  Widget build(BuildContext context) => const AddressFormPage();
}
