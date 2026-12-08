import 'package:chirp_journal/services/account.dart';
import 'package:flutter/material.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/database.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:side_sheet/side_sheet.dart';
import 'package:url_launcher/url_launcher.dart';

class Feedback extends StatefulWidget {
  const Feedback({super.key});

  @override
  State<Feedback> createState() => _FeedbackState();
}

class _FeedbackState extends State<Feedback> {
  final TextEditingController _textEditingController = TextEditingController();
  RxInt rating = 0.obs;

  void setRating(int value) {
    if (rating.value == value) {
      rating.value = 0; // * Unset the rating if the same star is clicked
    } else {
      rating.value = value; // * Set the rating to the clicked star's value
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16.0,
        right: 16.0,
        top: 12.0,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12.0,
      ),
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.all(0.0),
            title: Text('Feedback', style: Get.theme.textTheme.headlineSmall),
            trailing: IconButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              icon: const Icon(Icons.close),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                spacing: 12.0,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Rate your experience',
                    style: Get.theme.textTheme.titleLarge,
                  ),
                  Obx(() {
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: List.generate(5, (index) {
                        return IconButton(
                          onPressed: () => setRating(index + 1),
                          icon: ShaderMask(
                            blendMode: BlendMode.srcIn,
                            shaderCallback: (Rect bounds) {
                              return RadialGradient(
                                center: Alignment.center,
                                radius: 1.0,
                                colors: rating.value > index
                                    ? [
                                        const Color(0xFFFFD700), // Bright gold
                                        const Color(
                                          0xFFD4AF37,
                                        ), // Standard gold
                                        const Color(0xFFCD7F32), // Darker gold
                                      ]
                                    : [
                                        Get.theme.colorScheme.outline,
                                        Get.theme.colorScheme.outline,
                                      ],
                              ).createShader(bounds);
                            },
                            child: Icon(
                              rating.value > index
                                  ? Icons.star
                                  : Icons.star_outline,
                              size: 40,
                              color: Colors.white,
                            ),
                          ),

                          // Icon(
                          //   rating.value > index
                          //       ? Icons.star
                          //       : Icons.star_outline,
                          //   color: rating.value > index
                          //       ? const Color(0xFFD4AF37)
                          //       : Get.theme.colorScheme.outline,
                          //   size: 40,
                          // ),
                        );
                      }),
                    );
                  }),
                  Text(
                    'Do you have any feedback or suggestion on how we can improve our app?',
                    style: Get.theme.textTheme.bodyLarge!.copyWith(
                      color: Get.theme.colorScheme.onSurface,
                    ),
                  ),
                  TextFormField(
                    decoration: InputDecoration(
                      filled: false,
                      labelText: 'Feedback',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 4.0,
                      ),
                    ),
                    maxLines: 6,
                    minLines: 4,
                    keyboardType: TextInputType.multiline,
                    controller: _textEditingController,
                    textInputAction: TextInputAction.newline,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                  ),
                  Linkify(
                    onOpen: (LinkableElement link) async {
                      final Uri url = Uri.parse(link.url);
                      if (await canLaunchUrl(url)) {
                        await launchUrl(url);
                      } else {
                        DialogHelper.errorSnackBar(
                          body: 'Something went wrong',
                        );
                      }
                    },
                    text:
                        'Thank you for helping us make our app better. Your feedback plays a crucial role in shaping future updates and enhancements. We appreciate your support and continued usage of our app. If you have any further questions or need assistance, please open an issue at: \nhttps://github.com/NOVACOAX/chirp-journal/issues \n\n'
                        'By submitting your feedback, you agree to our Privacy Policy.',
                    style: Get.theme.textTheme.bodyMedium!.copyWith(
                      color: Get.theme.colorScheme.onSurface,
                    ),
                    linkStyle: TextStyle(
                      color: Get.theme.colorScheme.tertiary,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(),
          Row(
            spacing: 8.0,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: () {
                  Navigator.of(context).pop();
                },
                child: Text(
                  'Cancel',
                  style: Get.theme.textTheme.bodyLarge!.copyWith(
                    color: Get.theme.colorScheme.primary,
                  ),
                ),
              ),
              FilledButton(
                onPressed: () async {
                  DialogHelper.showLoading();
                  bool res = await Database().sendFeedback(
                    feedback: _textEditingController.text.trim(),
                    rating: rating.value,
                  );
                  DialogHelper.hideLoading();
                  // * The sheet may have been closed while sending.
                  if (!context.mounted) return;
                  if (res) {
                    Navigator.of(context).pop();
                    DialogHelper.successSnackBar(
                      top: true,
                      title: 'Thank you',
                      body: 'Your feedback has been sent',
                    );
                  } else {
                    DialogHelper.errorSnackBar(
                      top: true,
                      body: AccountService.instance.isServer
                          ? 'Feedback needs a Chirp account. Email '
                                'it or open an issue on GitHub instead.'
                          : 'Something went wrong!',
                    );
                  }
                },
                child: Text(
                  'Submit',
                  style: Get.theme.textTheme.bodyLarge!.copyWith(
                    color: Get.theme.colorScheme.onPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

void showFeedbackOverlay() {
  if (MediaQuery.of(Get.context!).size.width > 600) {
    SideSheet.right(
      context: Get.context!,
      sheetBorderRadius: 16,
      width: 400,
      sheetColor: Get.theme.colorScheme.surface,
      body: const Feedback(),
    );
  } else {
    showModalBottomSheet(
      context: Get.context!,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const Feedback(),
    );
  }
}
