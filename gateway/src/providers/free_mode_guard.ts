// Re-export central FreeOnlyGuard & ModelSelector for clean compatibility.
export {
  FreeOnlyGuard,
  FreeOnlyGuard as FreeModeGuard,
  ModelSelector,
  type FailoverType,
  type FreeOnlyCheckResult,
  type FreeOnlyCheckResult as FreeModeCheckResult,
  type ModelSelectionDecision,
  type ModelSelectionRequest,
  type RejectedCandidate,
} from './free_only_guard';
