export const RIDE_STATUS_LABELS: Record<string, string> = {
  pending: 'En attente',
  scheduled: 'Programmée',
  accepted: 'Acceptée',
  arrived: 'Chauffeur arrivé',
  in_progress: 'En cours',
  completed: 'Terminée',
  cancelled: 'Annulée',
};

export function getRideStatusLabel(status: string): string {
  return RIDE_STATUS_LABELS[status] || status;
}

export function getRideStatusBadgeClass(status: string): string {
  switch (status) {
    case 'completed':
      return 'badge badge-success';
    case 'cancelled':
      return 'badge badge-error';
    case 'in_progress':
    case 'accepted':
    case 'arrived':
      return 'badge badge-warning';
    case 'scheduled':
      return 'badge badge-info';
    default:
      return 'badge';
  }
}

export function getCancelledByLabel(cancelledBy?: string): string {
  switch (cancelledBy) {
    case 'client':
      return 'Client';
    case 'driver':
      return 'Chauffeur';
    case 'admin':
      return 'Administration';
    default:
      return cancelledBy || '—';
  }
}

export function getRefundStatusLabel(refundStatus?: string): string {
  switch (refundStatus) {
    case 'succeeded':
      return 'Effectué';
    case 'pending':
      return 'En cours';
    case 'failed':
      return 'Échec';
    case 'canceled':
      return 'Annulé';
    default:
      return refundStatus || 'Confirmé';
  }
}
