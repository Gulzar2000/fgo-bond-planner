(() => {
  const bridge = globalThis.AndroidPlanner;
  if (!bridge?.startUpdateCheck) return;
  const button = document.getElementById('app-update');
  const status = document.getElementById('app-update-status');
  globalThis.showPlannerUpdate = (state, message) => {
    button.disabled = state === 'checking' || state === 'downloading';
    button.textContent = state === 'available' ? '下载程序更新'
      : state === 'ready' ? '安装程序更新' : '检查程序更新';
    status.textContent = message;
  };
  document.getElementById('app-update-controls').hidden = false;
  button.addEventListener('click', () => bridge.openAppUpdate());
  bridge.startUpdateCheck();
})();
