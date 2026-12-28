const ACTION_COPY = {
  retry: {
    label: "重新排队",
    pending: "正在重试",
    success: "任务已重新排队",
  },
  cancel: {
    label: "取消任务",
    pending: "正在取消",
    success: "任务已取消",
  },
};

const SERVER_ERROR_COPY = {
  BAD_JOB_ACTION: "未知任务操作",
  JOB_NOT_FOUND: "任务不存在或已被清理",
  JOB_ACTION_NOT_ALLOWED: "当前任务状态不允许此操作",
  ADMIN_UNAUTHORIZED: "管理员权限已失效，请重新登录",
};

export function actionLabel(action) {
  return ACTION_COPY[action].label;
}

export function actionPendingLabel(action) {
  return ACTION_COPY[action].pending;
}

export function actionSuccessMessage(action) {
  return ACTION_COPY[action].success;
}

export function cancelConfirmationCopy(target) {
  return {
    title: "确认取消 AI 任务",
    body: "取消后任务会进入 cancelled 状态，当前处理进度不会继续推进。此操作会写入审计日志。",
    confirmLabel: "确认取消",
    cancelLabel: "返回",
    target,
  };
}

export function isActionDisabled(busyAction) {
  return busyAction !== null;
}

export function userFacingError(errorCode, status) {
  if (errorCode && SERVER_ERROR_COPY[errorCode]) {
    return SERVER_ERROR_COPY[errorCode];
  }
  if (status === 503) {
    return "后台暂不可用，请确认实时数据连接后再试";
  }
  if (status === 401) {
    return "登录状态已失效，请重新登录";
  }
  if (status === 0) {
    return "网络错误，请重试";
  }
  return status ? `操作失败(${status})` : "操作失败，请重试";
}
