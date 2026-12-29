// request() de api.ts tira el cuerpo JSON como texto; esto saca el "error"
// legible para mostrarlo en pantalla.
export const apiErrorText = (e: unknown, fallback = "Error") => {
  const message = e instanceof Error ? e.message : "";
  try {
    const parsed = JSON.parse(message);
    if (parsed?.error) return String(parsed.error);
  } catch {
    // no es JSON
  }
  return message || fallback;
};
