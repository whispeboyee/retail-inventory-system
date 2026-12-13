let csrf = ''

export async function request(path, { method = 'GET', body, query } = {}) {
  const params = new URLSearchParams(Object.entries(query || {}).filter(([, value]) => value !== '' && value != null))
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), 12000)
  try {
    const response = await fetch(`/api${path}${params.size ? `?${params}` : ''}`, {
      method, credentials: 'same-origin', signal: controller.signal,
      headers: { Accept: 'application/json', ...(method === 'GET' ? {} : { 'Content-Type': 'application/json', 'X-CSRF-Token': csrf }) },
      body: body == null ? undefined : JSON.stringify(body),
    })
    const result = await response.json().catch(() => null)
    if (!response.ok || !result || !Object.hasOwn(result, 'data')) {
      const error = new Error(result?.error?.message || (response.status === 401 ? '登录已失效，请重新登录。' : '服务暂时无法完成请求。'))
      Object.assign(error, { status: response.status, code: result?.error?.code, uncertain: response.status >= 500 || response.ok })
      if (response.status === 401 && !path.startsWith('/auth/')) {
        csrf = ''
        window.dispatchEvent(new Event('session-expired'))
      }
      throw error
    }
    if (result.data?.csrf_token) csrf = result.data.csrf_token
    return result.data
  } catch (error) {
    if (error.name === 'AbortError' || error instanceof TypeError) {
      throw Object.assign(new Error(error.name === 'AbortError' ? '请求超时，请先查询本次操作结果。' : '连接中断，请检查网络或 Flask 服务。'), { uncertain: true })
    }
    throw error
  } finally {
    clearTimeout(timer)
  }
}
