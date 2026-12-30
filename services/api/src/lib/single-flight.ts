/** Comparte solo una consulta simultánea; no guarda resultados tras terminar. */
export function singleFlight<T>(load: () => Promise<T>): () => Promise<T> {
  let pending: Promise<T> | undefined;
  return () => {
    if (!pending) {
      pending = Promise.resolve().then(load).finally(() => { pending = undefined; });
    }
    return pending;
  };
}
