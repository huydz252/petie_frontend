import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../domain/pet_repository.dart';

sealed class AppEvent {}

class LoadApp extends AppEvent {}

class Mutate extends AppEvent {
  final Future<void> Function(PetRepository) action;
  Mutate(this.action);
}

class AppState {
  final Json data;
  final bool loading;
  final String? error;
  const AppState({this.data = const {}, this.loading = false, this.error});
  List<Json> list(String key) => List<Json>.from(data[key] ?? []);
}

class AppBloc extends Bloc<AppEvent, AppState> {
  final PetRepository repository;
  late final StreamSubscription<Json> subscription;
  AppBloc(this.repository) : super(const AppState()) {
    on<LoadApp>((event, emit) async {
      await _load(emit);
    });
    on<Mutate>((event, emit) async {
      emit(AppState(data: state.data, loading: true));
      try {
        await event.action(repository);
        await _load(emit);
      } catch (e) {
        emit(AppState(data: state.data, error: _error(e)));
      }
    });
    subscription = repository.events.listen((_) => add(LoadApp()));
    add(LoadApp());
  }
  Future<void> _load(Emitter<AppState> emit) async {
    try {
      emit(AppState(data: await repository.load()));
    } catch (e) {
      emit(AppState(data: state.data, error: _error(e)));
    }
  }

  String _error(Object e) => e is DioException
      ? (e.response?.data is Map
                ? e.response?.data['message']?.toString()
                : null) ??
            'Không kết nối được máy chủ. Kiểm tra API_URL và mạng.'
      : e.toString();
  @override
  Future<void> close() async {
    await subscription.cancel();
    return super.close();
  }
}
