{{flutter_js}}
{{flutter_build_config}}

// 不注册 Service Worker：避免重新部署后旧缓存指向已删除的资源导致白屏。
_flutter.loader.load({
  onEntrypointLoaded: async function (engineInitializer) {
    const loading = document.getElementById('loading');
    try {
      const appRunner = await engineInitializer.initializeEngine();
      await appRunner.runApp();
      if (loading) loading.remove();
    } catch (error) {
      showBootError(error);
    }
  },
});

function showBootError(error) {
  const loading = document.getElementById('loading');
  const message =
    '加载失败：' +
    (error && error.message ? error.message : String(error || '未知错误')) +
    '\n请刷新页面重试，或换个浏览器打开。';
  if (loading) {
    loading.innerHTML =
      '<div style="max-width:320px;text-align:center;font:13px/1.7 -apple-system,BlinkMacSystemFont,\'PingFang SC\',sans-serif;color:#8A8A8E;white-space:pre-wrap;">' +
      message +
      '</div>';
  }
}

// 加载超过 10 秒就把等待时间显示出来，方便判断是慢还是卡死。
const bootStartedAt = Date.now();
setInterval(function () {
  const hint = document.getElementById('loading-hint');
  if (!hint) return;
  const seconds = Math.floor((Date.now() - bootStartedAt) / 1000);
  if (seconds < 10) return;
  hint.textContent =
    '已等待 ' + seconds + ' 秒，正在下载应用资源…\n' +
    '如果超过 1 分钟仍无变化，多半是网络线路问题，请换 Wi-Fi / 4G 或稍后再试。';
  hint.style.whiteSpace = 'pre-wrap';
  hint.style.textAlign = 'center';
  hint.style.padding = '0 26px';
}, 1000);
