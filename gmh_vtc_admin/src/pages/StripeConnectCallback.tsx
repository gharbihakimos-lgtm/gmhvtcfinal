import { CheckCircle2, RefreshCw } from 'lucide-react';

interface StripeConnectCallbackProps {
  mode: 'return' | 'reauth';
}

export function StripeConnectCallback({ mode }: StripeConnectCallbackProps) {
  const isReturn = mode === 'return';

  return (
    <div className="min-h-screen bg-[#0a0a0a] flex items-center justify-center p-6 text-white">
      <div className="max-w-md w-full bg-zinc-900 border border-zinc-800 rounded-2xl p-8 text-center shadow-2xl">
        <div
          className={`w-16 h-16 mx-auto mb-5 rounded-full flex items-center justify-center ${
            isReturn ? 'bg-emerald-500/15 text-emerald-400' : 'bg-amber-500/15 text-amber-400'
          }`}
        >
          {isReturn ? <CheckCircle2 className="w-9 h-9" /> : <RefreshCw className="w-9 h-9" />}
        </div>
        <h1 className="text-2xl font-bold mb-3">
          {isReturn ? 'Configuration enregistrée' : 'Action requise'}
        </h1>
        <p className="text-zinc-400 text-sm leading-relaxed mb-6">
          {isReturn
            ? 'Merci ! Vos informations bancaires Stripe ont bien été transmises à GMH VTC. Vous pouvez maintenant fermer cette page et revenir dans votre application Chauffeur.'
            : 'Le lien de vérification Stripe a expiré ou doit être relancé. Veuillez retourner dans votre application GMH VTC Chauffeur et appuyer de nouveau sur la configuration de vos paiements.'}
        </p>
        <div className="text-xs font-semibold tracking-[0.25em] text-amber-500 uppercase">
          GMH VTC
        </div>
      </div>
    </div>
  );
}
