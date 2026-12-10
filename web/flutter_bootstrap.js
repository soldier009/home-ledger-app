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
