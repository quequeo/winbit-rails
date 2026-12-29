// El backend responde 403 { code: "two_factor_required" } cuando falta el código
// de la app autenticadora. api.ts avisa con este evento y AdminLayout lleva a
// la pantalla de verificación.
export const TWO_FACTOR_REQUIRED_EVENT = "winbit:two-factor-required";
export const TWO_FACTOR_REQUIRED_MESSAGE = "TwoFactorRequired";

export const notifyTwoFactorRequired = () => {
  window.dispatchEvent(new CustomEvent(TWO_FACTOR_REQUIRED_EVENT));
};
