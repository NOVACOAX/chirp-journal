import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';

/// The `Analytics` class in Dart provides static methods for logging various user actions and events
/// using Firebase Analytics.
///
/// Nothing is logged while a draft (a rant) is open: a rant must leave no
/// trace, and anything logged then (added media, a pasted image, an entry
/// id) would be one.
class Analytics {
  static FirebaseAnalytics get _analytics => FirebaseAnalytics.instance;

  /// Whether to stay silent now.
  static bool get _quiet => DraftEntries.hasOpen;

  /// Receives events in place of Firebase, in tests.
  @visibleForTesting
  static void Function(String name, Map<String, Object>? parameters)?
  debugEvents;

  /// Logs a custom event unless [_quiet].
  static Future<void> _event(String name, Map<String, Object>? parameters) {
    if (_quiet) return Future.value();
    final sink = debugEvents;
    if (sink != null) {
      sink(name, parameters);
      return Future.value();
    }
    return _analytics.logEvent(name: name, parameters: parameters);
  }

  /// The function `userSignup` logs a user sign-up event with the specified sign-up method using
  /// analytics.
  ///
  /// Args:
  ///   signUpMethod (SignupMethod): The `signUpMethod` parameter is used to specify the method through
  /// which a user signs up. It is of type `SignupMethod` and is required for the `userSignup` function.
  static void userSignup({required SignupMethod signUpMethod}) async {
    if (_quiet) return;
    return _analytics.logSignUp(signUpMethod: signUpMethod.name);
  }

  /// The function `userLogin` logs a user login event with the specified login method using analytics.
  ///
  /// Args:
  ///   loginMethod (LoginMethod): The `loginMethod` parameter is a required parameter of type
  /// `LoginMethod`.
  static void userLogin({required LoginMethod loginMethod}) async {
    if (_quiet) return;
    return _analytics.logLogin(loginMethod: loginMethod.name);
  }

  /// The function `logSearch` logs a search term for analytics purposes.
  ///
  /// Args:
  ///   searchTerm (String): The `searchTerm` parameter is a required `String` parameter that represents
  /// the term being searched for in the logSearch function.
  static void logSearch({required String searchTerm}) async {
    if (_quiet) return;
    return _analytics.logSearch(searchTerm: searchTerm);
  }

  /// The `logFilter` function logs a filter search event with the specified filter term and result
  /// count.
  ///
  /// Args:
  ///
  ///   filterTerm (SearchType): The `filterTerm` parameter is of type `SearchType` and is
  /// required for the `logFilter` function. It is used to specify the filter term for the search event.
  ///
  ///   resultCount (int): The `resultCount` parameter is an optional integer value that represents the
  /// number of results returned by a search operation. It is used in the `logFilter` function to log
  /// analytics events related to filtering search results based on a specific filter term.
  static void logFilter({required String filterTerm, int? resultCount}) async {
    return _event('${filterTerm}_filter_search', {
      'result_count': resultCount ?? 0,
    });
  }

  /// This Dart function logs a share event with specified content type, item ID, and optional raw data.
  ///
  /// Args:
  ///
  ///   contentType (EntryShareContentType): The `contentType` parameter in the `logShare` function
  /// represents the type of content being shared. It is of type `EntryShareContentType`, which is
  /// an enum defining different types of content that can be shared.
  ///
  ///   entryId (String): The `entryId` parameter in the `logShare` function represents the unique
  /// identifier of the entry being shared. It is used to track and log the sharing activity for that
  /// specific entry.
  ///
  ///   raw (String): The `raw` parameter in the `logShare` function is a nullable String that
  /// represents additional raw data related to the share action. It is an optional parameter, so it may
  /// or may not be provided when calling the function.
  static void logShare({
    required EntryShareContentType contentType,
    required String entryId,
    String? raw,
  }) async {
    if (_quiet) return;
    return _analytics.logShare(
      contentType: contentType.name,
      itemId: entryId,
      method: 'share_plus',
      parameters: raw != null ? {'raw': raw} : null,
    );
  }

  /// The function `logImportJournal` logs an event for importing a journal with the specified type.
  ///
  /// Args:
  ///   journalType (JournalImportType): The `journalType` parameter is a required parameter of type
  /// `JournalImportType`. It is used to specify the type of journal being imported.
  static void logImportJournal({required JournalImportType journalType}) async {
    return _event('import_Journal', {'journal_type': journalType.name});
  }

  /// The function `logExportJournal` logs an event for exporting a journal with the specified method.
  ///
  /// Args:
  ///   journalMethod (JournalExportType): The `journalMethod` parameter is of type `JournalExportType`
  /// and is required for the `logExportJournal` function. It is used to specify the method of exporting
  /// journal entries.
  static void logExportJournal({required JournalExportType exportType}) async {
    return _event('export_Journal', {'journal_type': exportType.name});
  }

  /// The logAddMedia function logs an event with the name 'add_media' and includes the type parameter
  /// as a parameter.
  ///
  /// Args:
  ///   type (FileSelectType): The `type` parameter is used to specify the type of media being added.
  static void logAddMedia({required FileSelectType type}) async {
    return _event('add_media', {'type': type.name});
  }

  /// The `logEntryCreate` function logs an event with parameters for a new entry creation in an
  /// analytics system.
  ///
  /// Args:
  ///   page (NewEntryPageType): The `page` parameter represents the type of page from which the log
  /// entry is being created. It is of type `NewEntryPageType`.
  ///
  ///   buttonClicked (NewEntryButtonType): The `buttonClicked` parameter represents the type of button
  /// that was clicked on the New Entry page. It is an enum type called `NewEntryButtonType` which
  /// contains different button options.
  static void logEntryCreate({
    required NewEntryPageType page,
    required NewEntryButtonType buttonClicked,
  }) async {
    return _event('entry_create', {
      'page': page.name,
      'button_clicked': buttonClicked.name,
    });
  }

  /// The `logError` function logs an error event with the specified error message and optional error code.
  ///
  /// Args:
  ///   errorMessage (String): The `errorMessage` parameter is a required `String` that represents the
  /// error message to be logged.
  ///
  ///   errorCode (String?): The `errorCode` parameter is an optional `String` that represents the error
  /// code to be logged.
  static void logError({
    required String errorMessage,
    String? errorCode,
  }) async {
    return _event('app_error_occurred', {
      'message': errorMessage,
      'code': errorCode ?? 'unknown',
    });
  }

  /// The `logEvent` function logs a general event with the specified name and optional parameters.
  ///
  /// Args:
  ///   eventName (String): The `eventName` parameter is a required `String` that represents the name of
  /// the event to be logged.
  ///
  ///   parameters (Map<String, dynamic>?): The `parameters` parameter is an optional `Map` that contains
  /// key-value pairs representing additional data to be logged with the event.
  static void logEvent({
    required String name,
    Map<String, dynamic>? parameters,
  }) async {
    // * Firebase takes no null values; a plain cast would throw.
    return _event(
      name,
      parameters == null
          ? null
          : {
              for (final e in parameters.entries)
                if (e.value != null) e.key: e.value as Object,
            },
    );
  }
}
