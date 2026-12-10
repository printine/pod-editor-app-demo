import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import 'app/config.dart';
import 'app/network/api_client.dart';
import 'app/pages/home_page.dart';
import 'app/ui/ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The editor pages find the API client with Get.find<ApiClient>().
  Get.put(ApiClient(config: AppConfig.fromEnvironment()), permanent: true);
  runApp(const PodEditorDemoApp());
}

class PodEditorDemoApp extends StatelessWidget {
  const PodEditorDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(390, 824),
      minTextAdapt: true,
      builder: (context, child) => GetMaterialApp(
        title: 'Printine Editor SDK',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: AppNotice.messengerKey,
        theme: appTheme(),
        locale: const Locale('en', 'US'),
        home: const HomePage(),
      ),
    );
  }
}
