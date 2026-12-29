// Browser helpers for the health module: dictation, barcode scanning, reminders.
(function () {
  const Speech = window.SpeechRecognition || window.webkitSpeechRecognition;
  let recognition = null;

  window.lifeHealthCanListen = () => !!Speech;
  window.lifeHealthListen = () =>
    new Promise((resolve) => {
      if (!Speech) return resolve('!unsupported');
      recognition = new Speech();
      recognition.lang = 'he-IL';
      recognition.interimResults = false;
      let text = '';
      let error = '';
      recognition.onresult = (e) => {
        text = Array.from(e.results).map((r) => r[0].transcript).join(' ');
      };
      recognition.onerror = (e) => (error = e.error);
      recognition.onend = () => {
        recognition = null;
        resolve(text || '!' + (error || 'no-speech'));
      };
      recognition.start();
    });
  window.lifeHealthStopListening = () => recognition && recognition.stop();

  window.lifeHealthCanScan = () =>
    'BarcodeDetector' in window && !!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia);

  window.lifeHealthScan = async () => {
    let stream;
    try {
      stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' } });
    } catch (_) {
      return '!denied';
    }
    const detector = new BarcodeDetector({ formats: ['ean_13', 'ean_8', 'upc_a', 'upc_e'] });
    const box = document.createElement('div');
    box.style.cssText =
      'position:fixed;inset:0;z-index:2147483647;background:#000;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:16px;color:#fff;font-family:Heebo,Arial,sans-serif';
    const hint = document.createElement('p');
    hint.textContent = 'כוונו את המצלמה לברקוד';
    const video = document.createElement('video');
    video.setAttribute('playsinline', '');
    video.muted = true;
    video.srcObject = stream;
    video.style.cssText = 'width:100%;max-width:520px;max-height:70vh;object-fit:contain';
    const cancel = document.createElement('button');
    cancel.textContent = 'ביטול';
    cancel.style.cssText = 'font:inherit;font-size:16px;padding:12px 32px;border:0;border-radius:12px;background:#fff;color:#152033';
    box.append(hint, video, cancel);
    document.body.appendChild(box);
    await video.play().catch(() => {});
    return new Promise((resolve) => {
      let done = false;
      const finish = (code) => {
        if (done) return;
        done = true;
        stream.getTracks().forEach((t) => t.stop());
        box.remove();
        resolve(code);
      };
      cancel.onclick = () => finish('');
      const tick = async () => {
        if (done) return;
        try {
          const found = await detector.detect(video);
          if (found.length) return finish(found[0].rawValue);
        } catch (_) {}
        setTimeout(tick, 250);
      };
      tick();
    });
  };

  window.lifeHealthCanNotify = () => 'Notification' in window;
  window.lifeHealthAskNotify = async () =>
    'Notification' in window && (await Notification.requestPermission()) === 'granted';
  window.lifeHealthNotify = async (key, title, body) => {
    if (!('Notification' in window) || Notification.permission !== 'granted') return false;
    if (localStorage.getItem('life-health-reminded') === key) return false;
    localStorage.setItem('life-health-reminded', key);
    const options = { body, icon: 'icons/Icon-192.png', dir: 'rtl', lang: 'he' };
    try {
      new Notification(title, options);
    } catch (_) {
      // Android Chrome only shows notifications through a service worker.
      const reg = await navigator.serviceWorker.register('push/sw.js', { scope: './push/' });
      await reg.showNotification(title, options);
    }
    return true;
  };
})();
