import '../domain/tag_item.dart';
import '../l10n/app_localizations.dart';

String tagErrorMessage(AppLocalizations l10n, TagException error) =>
    switch (error.error) {
      TagError.empty => l10n.tagNameEmpty,
      TagError.tooLong => l10n.tagNameTooLong,
      TagError.duplicate => l10n.tagNameDuplicate,
      TagError.missing => l10n.tagNoLongerExists,
    };
