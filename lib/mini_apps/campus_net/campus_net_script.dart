import 'dart:convert';

import '../../core/config/campus_config.dart';

/// 安工程校园网锐捷 SAM+ 门户自动化注入脚本构造器。
///
/// 适配两步式 Angular SPA 门户：
/// 1) 自动关闭门户公告与终端威胁弹窗；
/// 2) 填写学号/密码（通过原生 value setter 触发 Angular 表单更新）并提交；
/// 3) 等待服务选择弹窗或独立页 `/portal/entry/pc/serviceSelection`，选择运营商并点「确定」；
/// 4) 遇图形验证码立即回调原生层展开网页交由用户接管；
/// 5) 支持已在线时先点「我要下线」再重新认证（强制续期）。
class CampusNetScript {
  CampusNetScript._();

  static const String jsChannelName = 'AhpuCampusNet';

  /// 生成一次性可幂等执行的自动认证脚本；敏感账号密码经 `jsonEncode` 安全转义。
  static String build({
    required String username,
    required String password,
    required List<String> operatorKeywords,
    required bool forceRelogin,
    String? allowedPortalHost,
  }) {
    final payload = jsonEncode({
      'username': username,
      'password': password,
      'operators': operatorKeywords,
      'forceRelogin': forceRelogin,
      'defaultHost': CampusHosts.campusNet.toLowerCase(),
      'extraHost': (allowedPortalHost ?? '').toLowerCase(),
    });
    return '''
(function() {
  if (window.__ahpuCampusNetRunning) return;
  const cfg = $payload;
  const host = (location.hostname || '').toLowerCase();
  const isPortalHost =
    host === cfg.defaultHost ||
    (cfg.extraHost && host === cfg.extraHost) ||
    /\\/(?:e)?portal\\//i.test(location.pathname || '');
  if (!isPortalHost) return;
  window.__ahpuCampusNetRunning = true;

  function emit(type, message) {
    try {
      if (window.$jsChannelName && typeof window.$jsChannelName.postMessage === 'function') {
        window.$jsChannelName.postMessage(JSON.stringify({
          type: type,
          message: message || '',
          host: location.hostname || '',
          path: location.pathname || ''
        }));
      }
    } catch (_) {}
  }

  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  async function waitUntil(fn, timeoutMs, stepMs) {
    const end = Date.now() + timeoutMs;
    while (Date.now() < end) {
      try {
        const v = fn();
        if (v) return v;
      } catch (_) {}
      await sleep(stepMs || 220);
    }
    return null;
  }

  function isVisible(el) {
    if (!el) return false;
    const style = window.getComputedStyle(el);
    if (!style || style.display === 'none' || style.visibility === 'hidden' || Number(style.opacity) === 0) {
      return false;
    }
    const rect = el.getBoundingClientRect();
    return rect.width > 2 && rect.height > 2;
  }

  function textOf(el) {
    return ((el && (el.innerText || el.textContent || el.value)) || '').replace(/\\s+/g, ' ').trim();
  }

  function pageText() {
    return textOf(document.body || document.documentElement);
  }

  function setNativeValue(el, value) {
    const proto = Object.getPrototypeOf(el);
    const desc = Object.getOwnPropertyDescriptor(proto, 'value') ||
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
    el.focus();
    if (desc && desc.set) {
      desc.set.call(el, value);
    } else {
      el.value = value;
    }
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    el.dispatchEvent(new Event('blur', { bubbles: true }));
  }

  function clickLike(el) {
    if (!el) return;
    try { el.scrollIntoView({ block: 'center', inline: 'center' }); } catch (_) {}
    try {
      el.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true }));
      el.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true }));
      el.click();
    } catch (_) {
      try { el.click(); } catch (__) {}
    }
  }

  function findClickable(words) {
    const nodes = Array.from(document.querySelectorAll('button, a, [role="button"], input[type="button"], input[type="submit"], span, div'));
    for (const word of words) {
      for (const el of nodes) {
        if (!isVisible(el)) continue;
        if (el.disabled || el.getAttribute('aria-disabled') === 'true') continue;
        const txt = textOf(el);
        if (!txt || txt.length > 24) continue;
        if (txt === word || txt.includes(word)) {
          if (el.tagName === 'DIV' && el.children.length > 2) continue;
          return el;
        }
      }
    }
    return null;
  }

  function hasFailureAlert() {
    const txt = pageText();
    return /认证失败|密码错误|账号不存在|余额不足|在线设备数|超限|欠费/.test(txt);
  }

  function dismissBlockingDialogs() {
    for (let i = 0; i < 3; i++) {
      if (hasFailureAlert()) return;
      const modals = Array.from(document.querySelectorAll('.ant-modal, .el-dialog, .modal, [role="dialog"]')).filter(isVisible);
      let closed = false;
      for (const m of modals) {
        const mt = textOf(m);
        if (/请选择服务|选择运营商|服务选择/.test(mt)) continue;
        if (/公告|通知|提示|终端|安全/.test(mt)) {
          const btn = Array.from(m.querySelectorAll('button, a, span')).find((b) =>
            isVisible(b) && /^(我知道了|知道了|确认|确定|关闭|×|X)\$/.test(textOf(b))
          );
          if (btn) {
            clickLike(btn);
            closed = true;
          }
        }
      }
      if (!closed) break;
    }
  }

  function findPasswordInput() {
    return Array.from(document.querySelectorAll('input[type="password"]')).find(isVisible) || null;
  }

  function findUsernameInput() {
    const inputs = Array.from(document.querySelectorAll('input')).filter((el) => {
      if (!isVisible(el) || el.disabled || el.readOnly) return false;
      const t = (el.type || 'text').toLowerCase();
      return t === 'text' || t === 'tel' || t === 'email' || t === '';
    });
    const byHint = inputs.find((el) => {
      const meta = [el.name, el.id, el.placeholder, el.getAttribute('aria-label')].join(' ');
      return /user|account|学号|账号|用户名/i.test(meta) && !/code|captcha|验证/i.test(meta);
    });
    return byHint || inputs.find((el) => !/code|captcha|验证/i.test([el.name, el.id, el.placeholder].join(' '))) || null;
  }

  function hasVisibleCaptcha() {
    return Array.from(document.querySelectorAll('input')).some((el) => {
      if (!isVisible(el)) return false;
      const meta = [el.name, el.id, el.placeholder, el.getAttribute('aria-label')].join(' ');
      return /captcha|vcode|verify|validcode|验证码/i.test(meta);
    });
  }

  function isServiceSelectionView() {
    if (/serviceSelection/i.test(location.href)) return true;
    const txt = pageText();
    return (/请选择服务|选择运营商|服务选择/.test(txt)) && !findPasswordInput();
  }

  function isOnlineView() {
    if (findPasswordInput() || isServiceSelectionView()) return false;
    const txt = pageText();
    return /我要下线|认证成功|登录成功|您已上线|当前在线/.test(txt);
  }

  function pickOperator(keywords) {
    const targets = (keywords && keywords.length) ? keywords : ['中国电信', '电信'];
    const all = Array.from(document.querySelectorAll('label, li, button, .ant-radio-wrapper, .el-radio, [role="radio"], [role="option"], span, div')).filter(isVisible);
    for (const kw of targets) {
      const hit = all.find((el) => {
        const t = textOf(el);
        return t && t.length <= 36 && (t === kw || t.includes(kw)) && el.children.length <= 3;
      });
      if (hit) {
        clickLike(hit);
        const radio = hit.querySelector('input[type="radio"]');
        if (radio && !radio.checked) clickLike(radio);
        return true;
      }
    }
    return false;
  }

  async function run() {
    try {
      emit('progress', '正在等待门户页面渲染…');
      await waitUntil(() => pageText().length > 10, 6000, 200);
      dismissBlockingDialogs();

      if (isOnlineView()) {
        if (!cfg.forceRelogin) {
          emit('already_online', '校园网当前已在线');
          return;
        }
        emit('progress', '当前已在线，正在执行下线重连…');
        const logoutBtn = findClickable(['我要下线', '下线', '注销']);
        if (!logoutBtn) {
          emit('failed', '未找到下线按钮，请在网页中手动操作');
          return;
        }
        clickLike(logoutBtn);
        await sleep(600);
        const confirmLogout = findClickable(['确定', '确认']);
        if (confirmLogout) clickLike(confirmLogout);
        const backToLogin = await waitUntil(() => findPasswordInput() || findClickable(['重新登录']), 8000, 250);
        if (!backToLogin) {
          emit('failed', '下线后未返回登录页，请手动重试');
          return;
        }
        const reloginBtn = findClickable(['重新登录']);
        if (reloginBtn && !findPasswordInput()) {
          clickLike(reloginBtn);
          await waitUntil(() => findPasswordInput(), 6000, 250);
        }
      } else if (/已下线|重新登录/.test(pageText()) && !findPasswordInput()) {
        const reloginBtn = findClickable(['重新登录']);
        if (reloginBtn) {
          clickLike(reloginBtn);
          await waitUntil(() => findPasswordInput(), 6000, 250);
        }
      }

      dismissBlockingDialogs();
      if (hasVisibleCaptcha()) {
        emit('captcha', '门户要求图形验证码，请在下方网页手动输入完成认证');
        return;
      }

      if (!isServiceSelectionView()) {
        const pwd = await waitUntil(() => findPasswordInput(), 6000, 200);
        if (!pwd) {
          if (isOnlineView()) {
            emit('already_online', '校园网当前已在线');
            return;
          }
          if (!isServiceSelectionView()) {
            emit('failed', '未检测到登录表单，可展开网页查看或手动登录');
            return;
          }
        } else {
          const user = findUsernameInput();
          if (!user) {
            emit('failed', '未检测到学号输入框，请展开网页手动登录');
            return;
          }
          emit('progress', '正在填写校园网账号与密码…');
          setNativeValue(user, cfg.username);
          setNativeValue(pwd, cfg.password);
          await sleep(180);
          const submitBtn = findClickable(['立即登录', '登 录', '登录', '认证']);
          if (!submitBtn) {
            emit('failed', '未找到登录按钮，请展开网页手动提交');
            return;
          }
          emit('progress', '正在提交账号认证…');
          clickLike(submitBtn);
          await sleep(400);
        }
      }

      const nextStage = await waitUntil(
        () => isServiceSelectionView() || isOnlineView() || hasFailureAlert() || hasVisibleCaptcha(),
        7000,
        250
      );
      dismissBlockingDialogs();
      if (hasVisibleCaptcha()) {
        emit('captcha', '门户要求图形验证码，请在下方网页手动输入完成认证');
        return;
      }
      if (isOnlineView()) {
        emit('success', '校园网认证成功');
        return;
      }
      if (isServiceSelectionView()) {
        emit('progress', '正在选择运营商并确认上线…');
        const beforeUrl = location.href;
        for (let attempt = 0; attempt < 3; attempt++) {
          dismissBlockingDialogs();
          const picked = pickOperator(cfg.operators);
          if (!picked && attempt === 0) {
            await sleep(500);
            pickOperator(cfg.operators);
          }
          await sleep(220);
          const confirmBtn = findClickable(['确定', '确认', '提交', '连接']);
          if (confirmBtn) {
            clickLike(confirmBtn);
          }
          const done = await waitUntil(() => {
            if (isOnlineView()) return 'online';
            if (location.href !== beforeUrl && !isServiceSelectionView() && !findPasswordInput()) return 'navigated';
            if (hasFailureAlert()) return 'alert';
            return null;
          }, 5500, 250);
          if (done === 'online' || done === 'navigated') {
            emit('success', '校园网认证已提交，正在核验联网…');
            return;
          }
          if (done === 'alert') {
            const ack = findClickable(['我知道了', '知道了', '关闭']);
            if (ack) clickLike(ack);
            await sleep(450);
            continue;
          }
        }
        emit('failed', '选择运营商后未收到成功反馈，请展开网页核对错误提示');
        return;
      }
      if (hasFailureAlert()) {
        emit('failed', '门户返回认证失败，请核对学号、密码或运营商设置');
        return;
      }
      emit('success', '已提交认证请求，正在核验外网连通性…');
    } catch (e) {
      emit('failed', '自动认证执行异常：' + (e && e.message ? e.message : e));
    } finally {
      window.__ahpuCampusNetRunning = false;
    }
  }

  run();
})();
''';
  }
}
