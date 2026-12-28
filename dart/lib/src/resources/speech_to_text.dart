/// Speech to Text over REST: `transcribe`, async jobs and transcript export.
library;

import 'dart:convert';

import 'package:meta/meta.dart';

import '../client.dart';
import '../errors.dart';
import '../files.dart';
import '../models/base.dart';
import '../models/enums.dart';
import '../models/speech_to_text.dart';
import '../models/text_to_speech.dart'
    show DeleteResult, JobInitiated, StreamToken;
import '../operations.dart';
import '../pagination.dart';
import '../params.dart';
import '../polling.dart';
import '../response.dart';
import '../streaming/api.dart' as streaming;
import '../streaming/options.dart' show ReconnectPolicy;
import '../streaming/stt_session.dart' show SttLiveSession, SttSession;
import '../streaming/types.dart';
import '../transport/http_transport.dart' show ApiRequest, ApiResponse;
import 'context.dart';

/// The multipart fields. Their names are snake_case, and `terminology`
/// travels as a JSON string. Only the options that were set are sent:
/// without `language`, the API detects Arabic or English (`auto`).
Map<String, String> _form(
  String? language,
  bool? numbersAsDigits,
  bool? identifySpeakers,
  Terminology? terminology,
) =>
    {
      if (language != null) 'language': language,
      if (numbersAsDigits != null)
        'numbers_as_digits': formValue(numbersAsDigits),
      if (identifySpeakers != null)
        'identify_speakers': formValue(identifySpeakers),
      if (terminology != null) 'terminology': terminology.encode(),
    };

final _parseResult = modelParser(SttResult.fromJson, 'SttResult');
final _parseInitiated = modelParser(JobInitiated.fromJson, 'JobInitiated');
final _parseStreamToken = modelParser(StreamToken.fromJson, 'StreamToken');
final _parseJob = modelParser(SttJob.fromJson, 'SttJob');

/// `transcribe` after `202 Processing`: poll the job every 5 s.
final _syncJob = SyncJob<SttResult, SttJob>(
  get: sttJobsGet,
  parse: _parseJob,
  statusOf: (job) => job.status,
  errorOf: (job) => job.error,
  interval: sttPollInterval,
  toResult: (job) => SttResult.fromJson(
    syncResultJson(job.id, job.raw),
    requestId: job.requestId,
  ),
);

String _parseText(ApiResponse response) =>
    utf8.decode(response.body, allowMalformed: true);

TranscriptExport _parseExport(ApiResponse response) {
  final Object? data;
  try {
    data = jsonDecode(utf8.decode(response.body));
  } on FormatException {
    throw const FormatException('the JSON export is not valid JSON');
  }
  return TranscriptExport.fromJson(
    jsonObject(data, 'TranscriptExport'),
    requestId: response.requestId,
  );
}

/// Speech to Text: `client.speechToText`.
final class SpeechToText {
  /// Internal: the client creates it.
  @internal
  SpeechToText(this._context) : jobs = SttJobs._(_context);

  final ClientContext _context;

  /// Async jobs.
  final SttJobs jobs;

  /// Opens a live Speech to Text session for PCM16LE mono audio at
  /// [sampleRate] Hz. Completes once the session has started (and
  /// [terminology] is confirmed). Sessions never reconnect on their own.
  ///
  /// [language] is `auto` (the API's default when it is left out: detects
  /// Arabic or English), `ar` or `en`.
  Future<SttSession> connect({
    required int sampleRate,
    String? language,
    Terminology? terminology,
    String encoding = 'pcm_s16le',
    Duration? waitForSlot,
  }) =>
      streaming.connectStt(
        _context.client.streamOptions(),
        sampleRate: sampleRate,
        language: language,
        terminology: terminology?.toJson(),
        encoding: encoding,
        waitForSlot: waitForSlot,
      );

  /// Transcribes a PCM16LE [source], rolling over to new sessions past the
  /// session limit. Emits [Transcript] events plus [StreamErrorEvent],
  /// [Reconnected], [AudioDropped] and [SessionSaved].
  ///
  /// [language] is as for [connect]; every session uses the same one.
  Stream<TranscribeEvent> transcribeStream(
    Stream<List<int>> source, {
    required int sampleRate,
    String? language,
    Terminology? terminology,
    Duration segmentLength = const Duration(seconds: 14),
    ReconnectPolicy reconnect = const ReconnectPolicy(),
    bool realtime = false,
    String encoding = 'pcm_s16le',
    Duration? waitForSlot,
  }) =>
      streaming.transcribeStream(
        _context.client.streamOptions(),
        source,
        sampleRate: sampleRate,
        language: language,
        terminology: terminology?.toJson(),
        segmentLength: segmentLength,
        reconnect: reconnect,
        realtime: realtime,
        encoding: encoding,
        waitForSlot: waitForSlot,
      );

  /// Opens a live Speech to Text session for PCM16LE mono audio at
  /// [sampleRate] Hz: [PartialTranscript] events while the user speaks, and
  /// a [Transcript] for each sentence once the speaker pauses. Completes
  /// once the session has started. Sessions never reconnect on their own.
  ///
  /// [language] is as for [connect]. Terminology is not available on the
  /// live stream.
  Future<SttLiveSession> connectLive({
    required int sampleRate,
    String? language,
    String encoding = 'pcm_s16le',
    Duration? waitForSlot,
  }) =>
      streaming.connectSttLive(
        _context.client.streamOptions(),
        sampleRate: sampleRate,
        language: language,
        encoding: encoding,
        waitForSlot: waitForSlot,
      );

  /// Transcribes a PCM16LE [source] over the live stream, reconnecting
  /// after a dropped connection and rolling over to new sessions past the
  /// session limit. Emits [PartialTranscript] events (unless [partials] is
  /// `false`) and a [Transcript] per sentence, plus [StreamErrorEvent],
  /// [Reconnected], [AudioDropped] and [SessionSaved].
  ///
  /// [language] is as for [connect]; every session uses the same one.
  Stream<LiveTranscribeEvent> transcribeLive(
    Stream<List<int>> source, {
    required int sampleRate,
    String? language,
    ReconnectPolicy reconnect = const ReconnectPolicy(),
    bool realtime = false,
    String encoding = 'pcm_s16le',
    Duration? waitForSlot,
    bool partials = true,
  }) =>
      streaming.transcribeLive(
        _context.client.streamOptions(),
        source,
        sampleRate: sampleRate,
        language: language,
        reconnect: reconnect,
        realtime: realtime,
        encoding: encoding,
        waitForSlot: waitForSlot,
        partials: partials,
      );

  /// The client this belongs to. Internal: for the streaming layer.
  @internal
  EchoNova get client => _context.client;

  /// Transcribes [file] and waits for the result.
  ///
  /// * [language]: `auto` (the API's default when it is left out) detects
  ///   Arabic or English; `ar` for Arabic and mixed Arabic/English, `en`
  ///   only for wholly English speech. [SttResult.language] reports it as
  ///   the API returns it, which can be `auto`.
  /// * [numbersAsDigits]: write spoken numbers as digits (the API's default
  ///   is `true`).
  /// * [identifySpeakers]: split the transcript into timed segments, each
  ///   with its speaker.
  /// * [terminology]: your own terms, applied to a corrected copy of the
  ///   transcript.
  ///
  /// Every call sends an `Idempotency-Key` (a new one, or
  /// [RequestOptions.idempotencyKey]), so it is retried safely after a lost
  /// response or a server error, with the upload sent again when it can
  /// be, and sent again every 5 s while the API says the first request with
  /// the key is still running. When the API answers that the job is still
  /// processing, this polls the job every 5 s and returns the same result;
  /// a failed job throws [JobFailedException]. Both waits share
  /// [RequestOptions.waitTimeout] (20 minutes); running out of it throws
  /// [JobWaitTimeoutException] or [RequestInProgressException].
  Future<SttResult> transcribe(
    AudioFile file, {
    String? language,
    bool? numbersAsDigits,
    bool? identifySpeakers,
    Terminology? terminology,
    RequestOptions? options,
  }) async =>
      _context.callSync(
        await _upload(sttTranscribe, file, language, numbersAsDigits,
            identifySpeakers, terminology, options),
        _parseResult,
        _syncJob,
      );

  /// [transcribe], returning the HTTP response too: after a wait for the
  /// job, the response of the last poll.
  Future<RawResponse<SttResult>> transcribeWithResponse(
    AudioFile file, {
    String? language,
    bool? numbersAsDigits,
    bool? identifySpeakers,
    Terminology? terminology,
    RequestOptions? options,
  }) async =>
      _context.callSyncRaw(
        await _upload(sttTranscribe, file, language, numbersAsDigits,
            identifySpeakers, terminology, options),
        _parseResult,
        _syncJob,
      );

  /// Gets a token that opens one Speech to Text stream, live or not, from a browser. Call it from
  /// your server.
  ///
  /// It works once, within 60 seconds: get a new one for every connection.
  Future<StreamToken> createStreamToken({RequestOptions? options}) =>
      _context.call(
        _context.request(sttCreateStreamToken, options: options),
        _parseStreamToken,
      );

  /// [createStreamToken], returning the HTTP response too.
  Future<RawResponse<StreamToken>> createStreamTokenWithResponse({
    RequestOptions? options,
  }) =>
      _context.callRaw(
        _context.request(sttCreateStreamToken, options: options),
        _parseStreamToken,
      );

  Future<ApiRequest> _upload(
    Operation operation,
    AudioFile file,
    String? language,
    bool? numbersAsDigits,
    bool? identifySpeakers,
    Terminology? terminology,
    RequestOptions? options,
  ) =>
      _uploadRequest(_context, operation, file, language, numbersAsDigits,
          identifySpeakers, terminology, options);
}

Future<ApiRequest> _uploadRequest(
  ClientContext context,
  Operation operation,
  AudioFile file,
  String? language,
  bool? numbersAsDigits,
  bool? identifySpeakers,
  Terminology? terminology,
  RequestOptions? options,
) async {
  final form = _form(language, numbersAsDigits, identifySpeakers, terminology);
  return context.request(
    operation,
    form: form,
    upload: await prepareUpload(file),
    options: options,
  );
}

/// Speech to Text jobs: `client.speechToText.jobs`.
final class SttJobs {
  SttJobs._(this._context);

  final ClientContext _context;

  /// Uploads [file] for an async transcription job. Get the result with
  /// [wait] or a webhook. The options are as for
  /// [SpeechToText.transcribe].
  ///
  /// Every call sends an `Idempotency-Key` (a new one, or
  /// [RequestOptions.idempotencyKey]), so it is retried safely after a lost
  /// response or a server error, with the upload sent again when it can
  /// be, and sent again every 5 s while the API says the first request with
  /// the key is still running, for up to [RequestOptions.waitTimeout] (20
  /// minutes); running out of it throws [RequestInProgressException].
  Future<JobInitiated> create(
    AudioFile file, {
    String? language,
    bool? numbersAsDigits,
    bool? identifySpeakers,
    Terminology? terminology,
    RequestOptions? options,
  }) async =>
      _context.call(
        await _uploadRequest(_context, sttJobsCreate, file, language,
            numbersAsDigits, identifySpeakers, terminology, options),
        _parseInitiated,
      );

  /// [create], returning the HTTP response too.
  Future<RawResponse<JobInitiated>> createWithResponse(
    AudioFile file, {
    String? language,
    bool? numbersAsDigits,
    bool? identifySpeakers,
    Terminology? terminology,
    RequestOptions? options,
  }) async =>
      _context.callRaw(
        await _uploadRequest(_context, sttJobsCreate, file, language,
            numbersAsDigits, identifySpeakers, terminology, options),
        _parseInitiated,
      );

  /// Gets a job.
  Future<SttJob> get(String jobId, {RequestOptions? options}) =>
      _context.call(_get(jobId, options), _parseJob);

  /// [get], returning the HTTP response too.
  Future<RawResponse<SttJob>> getWithResponse(
    String jobId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_get(jobId, options), _parseJob);

  ApiRequest _get(String jobId, RequestOptions? options) => _context.request(
        sttJobsGet,
        path: {'jobId': jobId},
        options: options,
      );

  /// Lists jobs, newest first: one page of at most [limit] (the API's
  /// default is 20, the maximum 100).
  Future<Page<SttJob>> list({
    int? offset,
    int? limit,
    RequestOptions? options,
  }) =>
      _context.call(
          _list(offset, limit, options), _page(offset, limit, options));

  /// [list], returning the HTTP response too.
  Future<RawResponse<Page<SttJob>>> listWithResponse({
    int? offset,
    int? limit,
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _list(offset, limit, options), _page(offset, limit, options));

  /// Every job, newest first, fetching pages of [limit] as they are
  /// needed. A job is never returned twice, even when new jobs shift the
  /// pages.
  Stream<SttJob> listAll({int? limit, RequestOptions? options}) =>
      allItems(() => list(limit: limit, options: options), (job) => job.id);

  ApiRequest _list(int? offset, int? limit, RequestOptions? options) =>
      _context.request(
        sttJobsList,
        query: pageQuery(offset, limit),
        options: options,
      );

  Page<SttJob> Function(ApiResponse) _page(
    int? offset,
    int? limit,
    RequestOptions? options,
  ) =>
      pageParser(
        SttJob.fromJson,
        'SttJob',
        offset: offset,
        limit: limit,
        fetch: (next) => list(offset: next, limit: limit, options: options),
      );

  /// Deletes a finished job and its audio.
  Future<DeleteResult> delete(String jobId, {RequestOptions? options}) =>
      _context.call(_delete(jobId, options), parseDelete);

  /// [delete], returning the HTTP response too.
  Future<RawResponse<DeleteResult>> deleteWithResponse(
    String jobId, {
    RequestOptions? options,
  }) =>
      _context.callRaw(_delete(jobId, options), parseDelete);

  ApiRequest _delete(String jobId, RequestOptions? options) => _context.request(
        sttJobsDelete,
        path: {'jobId': jobId},
        options: options,
      );

  /// Polls the job until it completes or fails, every 5 s by default
  /// ([pollInterval] can't be under 1 s), for up to [timeout].
  ///
  /// Throws [JobFailedException] for a failed job unless [raiseOnFailure]
  /// is false, and [JobWaitTimeoutException] after [timeout]; calling it
  /// again is safe. Every `wait` on one client shares a budget of 80 polls
  /// a minute.
  Future<SttJob> wait(
    String jobId, {
    Duration? pollInterval,
    Duration timeout = defaultWaitTimeout,
    bool raiseOnFailure = true,
  }) {
    final interval = checkPollInterval(pollInterval, sttPollInterval);
    return waitForJob(
      jobId: jobId,
      get: () => get(jobId),
      statusOf: (job) => job.status,
      errorOf: (job) => job.error,
      interval: interval,
      timeout: timeout,
      raiseOnFailure: raiseOnFailure,
      limiter: _context.pollLimiter,
      bucket: sttJobsGet.name,
      runtime: _context.runtime,
    );
  }

  /// Exports a completed transcript as text: [ExportFormat.txt] for the
  /// text, [ExportFormat.srt] for subtitles ([ExportFormat.json] gives the
  /// JSON as text; [exportJson] parses it).
  ///
  /// [lang] sets the language of the speaker labels: `en` (the default)
  /// gives "Speaker 1", `ar` gives "المتحدث 1".
  Future<String> export(
    String jobId, {
    required ExportFormat format,
    String? lang,
    RequestOptions? options,
  }) =>
      _context.call(_export(jobId, format, lang, options), _parseText);

  /// [export], returning the HTTP response too.
  Future<RawResponse<String>> exportWithResponse(
    String jobId, {
    required ExportFormat format,
    String? lang,
    RequestOptions? options,
  }) =>
      _context.callRaw(_export(jobId, format, lang, options), _parseText);

  /// Exports a completed transcript as JSON: text, speakers and timed
  /// segments. [lang] is as for [export].
  Future<TranscriptExport> exportJson(
    String jobId, {
    String? lang,
    RequestOptions? options,
  }) =>
      _context.call(
          _export(jobId, ExportFormat.json, lang, options), _parseExport);

  /// [exportJson], returning the HTTP response too.
  Future<RawResponse<TranscriptExport>> exportJsonWithResponse(
    String jobId, {
    String? lang,
    RequestOptions? options,
  }) =>
      _context.callRaw(
          _export(jobId, ExportFormat.json, lang, options), _parseExport);

  ApiRequest _export(
    String jobId,
    ExportFormat format,
    String? lang,
    RequestOptions? options,
  ) =>
      _context.request(
        sttJobsExport,
        path: {'jobId': jobId},
        query: {'format': format.name, if (lang != null) 'lang': lang},
        options: options,
      );

  /// Jobs that may have come from an upload whose response was lost.
  ///
  /// Lists jobs created from [sentAt] (an exception's `sentAt`) minus 5 s,
  /// newest first. It never picks one for you: concurrent uploads appear
  /// too, so check before you act.
  Future<List<SttJob>> findCandidates(DateTime sentAt) => findJobCandidates(
        listPage: (offset) => list(offset: offset, limit: 100),
        sentAt: sentAt,
        idOf: (job) => job.id,
        createdAtOf: (job) => job.createdAt,
        fromStream: (job) => job.stream != null,
      );
}
