import 'package:carousel_slider_plus/carousel_slider_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/routes.dart';

class Welcome extends StatefulWidget {
  const Welcome({super.key});
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  @override
  Widget build(BuildContext context) {
    final List<String> imgList = [
      '.assets/images/BG1.webp',
      '.assets/images/BG2.webp',
      '.assets/images/BG3.webp',
      '.assets/images/BG4.webp',
    ];

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    return LayoutBuilder(
      builder: (context, constraints) {
        final List<Widget> imageSliders = imgList
            .map(
              (item) => Stack(
                children: <Widget>[
                  Image.asset(
                    item,
                    fit: BoxFit.cover,
                    height: Get.height * 1.5,
                    width: Get.width,
                  ),
                ],
              ),
            )
            .toList();
        var children = [
          SizedBox(height: Get.height * 0.02),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                if (constraints.maxWidth < 600)
                  Image.asset(
                    '.assets/images/chirp_journal_logo_dark.png',
                    width: Get.width * 0.6,
                  ),
                Column(
                  children: [
                    Text(
                      'Welcome',
                      style: Get.theme.textTheme.displayLarge?.copyWith(
                        color: const Color(0xFFFFFFFF),
                        fontWeight: FontWeight.bold,
                        shadows: [
                          Shadow(
                            offset: const Offset(2.0, 2.0),
                            blurRadius: 8.0,
                            color: Colors.black.withValues(alpha: 0.5),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: constraints.maxWidth < 600
                          ? Get.height * 0.03
                          : Get.height * 0.05,
                    ),
                    SizedBox(
                      width: constraints.maxWidth < 600
                          ? Get.width * 0.85
                          : 400,
                      child: Text(
                        'Welcome to Chirp Journal! \n Capture your thoughts, memories, and dreams with ease.',
                        style: Get.theme.textTheme.headlineSmall?.copyWith(
                          color: const Color(0xFFFFFFFF),
                          shadows: [
                            Shadow(
                              offset: const Offset(2.0, 2.0),
                              blurRadius: 8.0,
                              color: Colors.black.withValues(alpha: 0.7),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            children: [
              RepaintBoundary(
                child:
                    ElevatedButton(
                          onPressed: () {
                            Get.toNamed(RouteClass.register);
                          },
                          style: ElevatedButton.styleFrom(
                            padding: EdgeInsets.symmetric(
                              vertical: constraints.maxWidth < 600
                                  ? Get.height * 0.012
                                  : 18,
                              horizontal: constraints.maxWidth < 600
                                  ? 100
                                  : 130,
                            ),
                            backgroundColor:
                                Get.theme.colorScheme.primaryContainer,
                            // shape: RoundedRectangleBorder(
                            //   borderRadius: BorderRadius.circular(8.0),
                            // ),
                          ),
                          child: Text(
                            'Join Us',
                            style: Get.theme.textTheme.titleLarge?.copyWith(
                              color: Get.theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        )
                        .animate(
                          onPlay: (controller) => controller.loop(count: 3),
                        )
                        .shimmer(delay: 700.ms, duration: 1800.ms)
                        .then(delay: 500.ms),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 15),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Have an account?',
                      style: Get.theme.textTheme.bodyLarge?.copyWith(
                        color: const Color(0xFFFFFFFF),
                        shadows: [
                          Shadow(
                            offset: const Offset(2.0, 2.0),
                            blurRadius: 8.0,
                            color: Colors.black.withValues(alpha: 0.7),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Get.toNamed(RouteClass.login);
                      },
                      child: Text(
                        'Login',
                        style: Get.theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFFC6C9A7),
                          shadows: [
                            Shadow(
                              offset: const Offset(2.0, 2.0),
                              blurRadius: 8.0,
                              color: Colors.black.withValues(alpha: 0.7),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: Get.height * 0.07),
            ],
          ),
        ];
        return Scaffold(
          backgroundColor: Get.theme.colorScheme.secondaryContainer,
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              RepaintBoundary(
                child: CarouselSlider(
                  options: CarouselOptions(
                    autoPlay: true,
                    height: double.infinity,
                    viewportFraction: 1,
                    enlargeCenterPage: true,
                    autoPlayCurve: Curves.fastOutSlowIn,
                  ),
                  items: imageSliders,
                ),
              ),
              SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: SizedBox(
                  height: Get.height,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth < 600) {
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: children,
                        );
                      } else {
                        return Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: Get.width * 0.05,
                            vertical: Get.height * 0.02,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Image.asset(
                                '.assets/images/chirp_journal_logo_dark.png',
                                width: Get.width * 0.25,
                              ),
                              Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: children,
                              ),
                            ],
                          ),
                        );
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
