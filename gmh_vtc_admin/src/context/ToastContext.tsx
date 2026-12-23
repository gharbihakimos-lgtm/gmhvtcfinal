import React, { createContext, useCallback, useContext, useState } from 'react';
import { CheckCircle2, AlertCircle, Info, X } from 'lucide-react';

type ToastKind = 'success' | 'error' | 'info';

interface ToastItem {
  id: number;
  kind: ToastKind;
  message: string;
}

interface ToastContextValue {
  showToast: (message: string, kind?: ToastKind) => void;
}

const ToastContext = createContext<ToastContextValue>({
  showToast: () => {},
});

// eslint-disable-next-line react-refresh/only-export-components
export const useToast = () => useContext(ToastContext);

export const ToastProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [toasts, setToasts] = useState<ToastItem[]>([]);

  const remove = useCallback((id: number) => {
    setToasts((prev) => prev.filter((item) => item.id !== id));
  }, []);

  const showToast = useCallback(
    (message: string, kind: ToastKind = 'info') => {
      const id = Date.now() + Math.floor(Math.random() * 1000);
      setToasts((prev) => [...prev.slice(-4), { id, kind, message }]);
      window.setTimeout(() => remove(id), kind === 'error' ? 6000 : 4000);
    },
    [remove]
  );

  return (
    <ToastContext.Provider value={{ showToast }}>
      {children}
      <div
        aria-live="polite"
        style={{
          position: 'fixed',
          bottom: '20px',
          right: '20px',
          zIndex: 9999,
          display: 'flex',
          flexDirection: 'column',
          gap: '10px',
          maxWidth: '380px',
          pointerEvents: 'none',
        }}
      >
        {toasts.map((toast) => {
          const palette =
            toast.kind === 'success'
              ? { bg: 'rgba(6, 78, 59, 0.95)', border: '#10b981', icon: <CheckCircle2 size={18} color="#34d399" /> }
              : toast.kind === 'error'
                ? { bg: 'rgba(127, 29, 29, 0.95)', border: '#ef4444', icon: <AlertCircle size={18} color="#fca5a5" /> }
                : { bg: 'rgba(30, 41, 59, 0.95)', border: '#3b82f6', icon: <Info size={18} color="#93c5fd" /> };
          return (
            <div
              key={toast.id}
              role={toast.kind === 'error' ? 'alert' : 'status'}
              style={{
                pointerEvents: 'auto',
                display: 'flex',
                alignItems: 'flex-start',
                gap: '10px',
                background: palette.bg,
                border: `1px solid ${palette.border}`,
                color: '#f8fafc',
                padding: '12px 14px',
                borderRadius: '10px',
                boxShadow: '0 10px 25px rgba(0, 0, 0, 0.35)',
                fontSize: '0.86rem',
                lineHeight: 1.4,
              }}
            >
              <span style={{ flexShrink: 0, marginTop: '1px' }}>{palette.icon}</span>
              <span style={{ flex: 1 }}>{toast.message}</span>
              <button
                type="button"
                onClick={() => remove(toast.id)}
                aria-label="Fermer"
                style={{
                  background: 'transparent',
                  border: 'none',
                  color: '#cbd5e1',
                  cursor: 'pointer',
                  padding: 0,
                  lineHeight: 1,
                }}
              >
                <X size={16} />
              </button>
            </div>
          );
        })}
      </div>
    </ToastContext.Provider>
  );
};
