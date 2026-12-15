import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import 'second_class_controller.dart';
import 'second_class_page.dart';
import 'second_class_study_card.dart';

/// 安徽工程大学第二课堂（`2ndc`）原生小程序入口。
///
/// 通过统一身份认证 CAS 免密直连安工程第二课堂 REST JSON 接口，
/// 提供五育学分总览、活动广场、原生报名/取消与课表日程同步，并保留网页版兜底。
final secondClassManifest = AppManifest(
  id: 'second-class',
  label: '第二课堂',
  color: const Color(0xFFFF6B35),
  icon: Icons.school_outlined,
  entry: (_) => const SecondClassPage(),
  studyCard: StudyCardContribution(
    order: 35,
    builder: (_) => const SecondClassStudyCard(),
    onRefresh: () => SecondClassController.instance.refresh(
      userInitiated: true,
      trigger: 'study_pull',
    ),
  ),
  onPortalBindingChanged: SecondClassController.instance.onPortalBindingChanged,
);
