package com.ihelio.soflick.core

/** A failure whose message is fit to show the user. Not retryable, unlike a transport IOException. */
class RemoteException(message: String) : Exception(message)
