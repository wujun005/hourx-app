import 'package:flutter/material.dart';
import 'package:get/get.dart';

void showToast(String message) {
  final context = Get.context;
  if (context == null) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(content: Text(message)));
}
